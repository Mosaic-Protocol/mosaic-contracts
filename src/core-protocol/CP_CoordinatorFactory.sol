// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator,
    CP_IModule
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    VM_IVaultManager,
    AG_IAuthorizer,
    PR_IPaymentProcessor,
    CP_IProtocolAdmin
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModuleFactory} from "@cp/interfaces/CP_IModuleFactory.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

// Internal Dependencies
import {CP_BeaconProxy} from "@cp/CP_BeaconProxy.sol";
import {
    CP_TransparentUpgradeableProxy
} from "@cp/CP_TransparentUpgradeableProxy.sol";
import {CP_ProxyAdmin} from "@cp/CP_ProxyAdmin.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";
import {
    ERC2771ContextUpgradeable,
    ContextUpgradeable
} from "@oz-up/metatx/ERC2771ContextUpgradeable.sol";
import {
    Ownable2StepUpgradeable,
    Initializable
} from "@oz-up/access/Ownable2StepUpgradeable.sol";

/**
 * @title   Mosaic Orchestrator Factory
 *
 * @notice  {CP_CoordinatorFactory} facilitates the deployment of {CP_WorkflowCoordinator}s and their
 *          associated modules for the Mosaic, ensuring seamless creation and
 *          configuration of various components in a single transaction.
 *
 * @dev     Utilizes {ERC2771ContextUpgradeable} for meta-transaction capabilities and {ERC165Upgradeable} for interface
 *          detection. {CP_WorkflowCoordinator}s are deployed through EIP-1167 minimal proxies for efficiency.
 *          Integrates with the module factory to instantiate necessary modules with custom
 *          configurations, supporting complex setup with interdependencies among modules.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_CoordinatorFactory is
    CP_ICoordinatorFactory,
    ERC2771ContextUpgradeable,
    Ownable2StepUpgradeable,
    ERC165Upgradeable
{
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(ERC165Upgradeable)
        returns (bool)
    {
        return interfaceId == type(CP_ICoordinatorFactory).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @inheritdoc CP_ICoordinatorFactory
    CP_IBeacon public override beacon;

    /// @inheritdoc CP_ICoordinatorFactory
    address public override moduleFactory;

    /// @dev	Maps the `id` to the {CP_WorkflowCoordinator}s.
    mapping(uint => address) private _orchestrators;

    /// @dev	The counter of the current {CP_WorkflowCoordinator} `id`.
    /// @dev	Starts counting from 1.
    uint private _orchestratorIdCounter;

    /// @dev	Maps a users address to a nonce.
    ///         Used for the create2-based deployment.
    mapping(address => uint) private _deploymentNonces;

    /// @dev    Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------------
    // Modifier

    /// @dev    Modifier to guarantee that the given id is valid.
    modifier validOrchestratorId(uint id) {
        if (id > _orchestratorIdCounter) {
            revert OrchestratorFactory__InvalidId();
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Constructor & Initializer

    constructor(address _trustedForwarder)
        ERC2771ContextUpgradeable(_trustedForwarder)
    {
        _disableInitializers();
    }

    /// @notice The factories initializer function.
    /// @param  governor_ The address of the {CP_ProtocolAdmin} contract.
    /// @param  beacon_ The address of the {CP_IBeacon} containing the {CP_WorkflowCoordinator} implementation.
    /// @param  moduleFactory_ The address of the {CP_ModuleFactory} contract.
    function init(address governor_, CP_IBeacon beacon_, address moduleFactory_)
        external
        initializer
    {
        __Ownable_init(governor_);

        if (!ERC165Upgradeable(address(beacon_))
                .supportsInterface(type(CP_IBeacon).interfaceId)) {
            revert OrchestratorFactory__InvalidBeacon();
        }
        beacon = beacon_;
        moduleFactory = moduleFactory_;
        emit OrchestratorFactoryInitialized(address(beacon_), moduleFactory_);
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc CP_ICoordinatorFactory
    function createOrchestrator(
        WorkflowConfig memory workflowConfig,
        ModuleConfig memory fundingManagerConfig,
        ModuleConfig memory authorizerConfig,
        ModuleConfig memory paymentProcessorConfig,
        ModuleConfig[] memory moduleConfigs
    ) external returns (CP_IWorkflowCoordinator) {
        address proxy;
        // If the workflow should fetch their updates themselves
        if (workflowConfig.independentUpdates) {
            // Deploy a proxy admin contract that owns the invidual proxies
            // Overwriting the independentUpdateAdmin as the ProxyAdmin will
            // be the actual admin of the proxy
            workflowConfig.independentUpdateAdmin = address(
                new CP_ProxyAdmin{salt: _createSalt()}(
                    workflowConfig.independentUpdateAdmin
                )
            );

            // Use an MosaicTransparentUpgradeableProxy as a proxy
            proxy = address(
                new CP_TransparentUpgradeableProxy{salt: _createSalt()}(
                    beacon, workflowConfig.independentUpdateAdmin, bytes("")
                )
            );
        }
        // If not then
        else {
            // Instead use the Beacon Structure Proxy
            proxy = address(new CP_BeaconProxy{salt: _createSalt()}(beacon));
        }

        // Map orchestrator proxy
        _orchestrators[++_orchestratorIdCounter] = proxy;

        // Deploy and cache {VM_IVaultManager} module.
        address fundingManager = CP_IModuleFactory(moduleFactory)
            .createAndInitModule(
                fundingManagerConfig.metadata,
                CP_IWorkflowCoordinator(proxy),
                fundingManagerConfig.configData,
                workflowConfig
            );

        // Deploy and cache {AG_IAuthorizer} module.
        address authorizer = CP_IModuleFactory(moduleFactory)
            .createAndInitModule(
                authorizerConfig.metadata,
                CP_IWorkflowCoordinator(proxy),
                authorizerConfig.configData,
                workflowConfig
            );

        // Deploy and cache {PR_IPaymentProcessor} module.
        address paymentProcessor = CP_IModuleFactory(moduleFactory)
            .createAndInitModule(
                paymentProcessorConfig.metadata,
                CP_IWorkflowCoordinator(proxy),
                paymentProcessorConfig.configData,
                workflowConfig
            );

        // Deploy and cache optional modules.
        address[] memory modules =
            _createModuleProxies(moduleConfigs, proxy, workflowConfig);

        emit OrchestratorCreated(_orchestratorIdCounter, proxy);

        // Initialize orchestrator.
        CP_IWorkflowCoordinator(proxy)
            .init(
                _orchestratorIdCounter,
                moduleFactory,
                modules,
                VM_IVaultManager(fundingManager),
                AG_IAuthorizer(authorizer),
                PR_IPaymentProcessor(paymentProcessor),
                CP_IProtocolAdmin(CP_IModuleFactory(moduleFactory).governor())
            );

        // Init the rest of the modules
        _initModules(modules, moduleConfigs, proxy);

        return CP_IWorkflowCoordinator(proxy);
    }

    /// @inheritdoc CP_ICoordinatorFactory
    function getOrchestratorByID(uint id)
        external
        view
        validOrchestratorId(id)
        returns (address)
    {
        return _orchestrators[id];
    }

    /// @inheritdoc CP_ICoordinatorFactory
    function getOrchestratorIDCounter() external view returns (uint) {
        return _orchestratorIdCounter;
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev	Creates the modules based on their `moduleConfigs.
    /// @param  moduleConfigs The config data of the modules that will be created with this function call.
    /// @param  orchestratorProxy The address of the {CP_WorkflowCoordinator} Proxy that will be linked to the modules.
    /// @param  workflowConfig The workflow's config data.
    function _createModuleProxies(
        ModuleConfig[] memory moduleConfigs,
        address orchestratorProxy,
        WorkflowConfig memory workflowConfig
    ) internal returns (address[] memory) {
        // Deploy and cache optional modules.

        address[] memory modules = new address[](moduleConfigs.length);
        for (uint i; i < moduleConfigs.length; ++i) {
            modules[i] = CP_IModuleFactory(moduleFactory)
                .createModuleProxy(
                    moduleConfigs[i].metadata,
                    CP_IWorkflowCoordinator(orchestratorProxy),
                    workflowConfig
                );
        }
        return modules;
    }

    /// @dev	Internal function to initialize the modules.
    /// @param  modules The modules to initialize.
    /// @param  moduleConfigs The config data of the modules that will be initialized.
    /// @param  proxy The address of the {CP_WorkflowCoordinator} Proxy that will be linked to the modules.
    function _initModules(
        address[] memory modules,
        ModuleConfig[] memory moduleConfigs,
        address proxy
    ) internal {
        // Deploy and cache optional modules.

        for (uint i; i < modules.length; ++i) {
            CP_IModule(modules[i])
                .init(
                    CP_IWorkflowCoordinator(proxy),
                    moduleConfigs[i].metadata,
                    moduleConfigs[i].configData
                );
        }
    }

    /// @dev	Internal function to generate salt for the create2-based deployment flow.
    ///         This salt is the hash of (msgSender, nonce), where the
    ///         nonce is an increasing number for each user.
    function _createSalt() internal returns (bytes32) {
        return keccak256(
            abi.encodePacked(_msgSender(), _deploymentNonces[_msgSender()]++)
        );
    }

    //--------------------------------------------------------------------------
    // ERC2771 Context Upgradeable

    /// Needs to be overridden, because they are imported via the Ownable2Step as well.
    function _msgSender()
        internal
        view
        virtual
        override(ERC2771ContextUpgradeable, ContextUpgradeable)
        returns (address sender)
    {
        return ERC2771ContextUpgradeable._msgSender();
    }

    /// Needs to be overridden, because they are imported via the Ownable2Step as well.
    function _msgData()
        internal
        view
        virtual
        override(ERC2771ContextUpgradeable, ContextUpgradeable)
        returns (bytes calldata)
    {
        return ERC2771ContextUpgradeable._msgData();
    }

    function _contextSuffixLength()
        internal
        view
        virtual
        override(ERC2771ContextUpgradeable, ContextUpgradeable)
        returns (uint)
    {
        return ERC2771ContextUpgradeable._contextSuffixLength();
    }
}
