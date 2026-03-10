// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator,
    VM_IVaultManager,
    PR_IPaymentProcessor,
    AG_IAuthorizer,
    CP_IProtocolAdmin
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {B_IModuleManager} from "@base/interfaces/B_IModuleManager.sol";

// Internal Dependencies
import {B_ModuleManager} from "@base/B_ModuleManager.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

// External Libraries
import {ERC165Checker} from "@oz/utils/introspection/ERC165Checker.sol";

/**
 * @title   Mosaic Orchestrator
 *
 * @dev     This Contract is the center and connecting block of all Modules in a
 *          Mosaic Workflow. It contains references to the essential contracts
 *          that make up a workflow. By inheriting the ModuleManager it allows for managing
 *          which modules make up the workflow.
 *
 *          An orchestrator is composed of a funding mechanism
 *          and a set of modules.
 *
 *          The token being accepted for funding is non-changeable and set during
 *          initialization. Authorization is performed via calling a non-changeable
 *          {AG_IAuthorizer} instance. Payments, initiated by modules, are processed
 *          via a non-changeable {PR_IPaymentProcessor} instance.
 *
 *          Each orchestrator has a unique id set during initialization.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_WorkflowCoordinator is CP_IWorkflowCoordinator, B_ModuleManager {
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(B_ModuleManager)
        returns (bool)
    {
        return interfaceId == type(CP_IWorkflowCoordinator).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev	Modifier to guarantee function is only callable by the admin of the workflow
    ///         address.
    modifier onlyOrchestratorAdmin() {
        bytes32 adminRole = authorizer.getAdminRole();

        if (!authorizer.hasRole(adminRole, _msgSender())) {
            revert Orchestrator__CallerNotAuthorized(adminRole, _msgSender());
        }
        _;
    }

    /// @dev	Modifier to guarantee that the given module is a logic module
    ///         and not the authorizer or the fundingManager or the paymentProcessor.
    /// @param  module_ The module to be checked.
    modifier onlyLogicModules(address module_) {
        // Revert given module to be removed is equal to current authorizer
        if (module_ == address(authorizer)) {
            revert Orchestrator__InvalidRemovalOfAuthorizer();
        }
        // Revert given module to be removed is equal to current fundingManager
        if (module_ == address(fundingManager)) {
            revert Orchestrator__InvalidRemovalOfFundingManager();
        }
        // Revert given module to be removed is equal to current paymentProcessor
        if (module_ == address(paymentProcessor)) {
            revert Orchestrator__InvalidRemovalOfPaymentProcessor();
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @inheritdoc CP_IWorkflowCoordinator
    uint public override(CP_IWorkflowCoordinator) orchestratorId;

    /// @inheritdoc CP_IWorkflowCoordinator
    VM_IVaultManager public override(CP_IWorkflowCoordinator) fundingManager;

    /// @inheritdoc CP_IWorkflowCoordinator
    AG_IAuthorizer public override(CP_IWorkflowCoordinator) authorizer;

    /// @inheritdoc CP_IWorkflowCoordinator
    PR_IPaymentProcessor
        public
        override(CP_IWorkflowCoordinator) paymentProcessor;

    /// @inheritdoc CP_IWorkflowCoordinator
    CP_IProtocolAdmin public override(CP_IWorkflowCoordinator) governor;

    /// @dev	Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Constructor & Initializer

    constructor(address _trustedForwarder) B_ModuleManager(_trustedForwarder) {
        _disableInitializers();
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function init(
        uint orchestratorId_,
        address moduleFactory_,
        address[] calldata modules,
        VM_IVaultManager fundingManager_,
        AG_IAuthorizer authorizer_,
        PR_IPaymentProcessor paymentProcessor_,
        CP_IProtocolAdmin governor_
    ) external override(CP_IWorkflowCoordinator) initializer {
        // Initialize upstream contracts.
        __ModuleManager_init(moduleFactory_, modules);

        // Set storage variables.
        orchestratorId = orchestratorId_;

        fundingManager = fundingManager_;
        authorizer = authorizer_;
        paymentProcessor = paymentProcessor_;

        governor = governor_;

        // Add necessary modules.
        // Note to not use the public addModule function as the factory
        // is (most probably) not authorized.

        _enforcePrivilegedModuleInterfaceCheck(
            address(fundingManager_), type(VM_IVaultManager).interfaceId
        );
        __ModuleManager_addModule(address(fundingManager_));

        _enforcePrivilegedModuleInterfaceCheck(
            address(authorizer_), type(AG_IAuthorizer).interfaceId
        );
        __ModuleManager_addModule(address(authorizer_));

        _enforcePrivilegedModuleInterfaceCheck(
            address(paymentProcessor_), type(PR_IPaymentProcessor).interfaceId
        );
        __ModuleManager_addModule(address(paymentProcessor_));

        emit OrchestratorInitialized(
            orchestratorId_,
            address(fundingManager_),
            address(authorizer_),
            address(paymentProcessor_),
            modules,
            address(governor_)
        );
    }

    //--------------------------------------------------------------------------
    // onlyOrchestratorAdmin Functions

    /// @inheritdoc CP_IWorkflowCoordinator
    function initiateSetAuthorizerWithTimelock(AG_IAuthorizer newAuthorizer)
        external
        onlyOrchestratorAdmin
    {
        address newAuthorizerAddress = address(newAuthorizer);
        _enforcePrivilegedModuleInterfaceCheck(
            newAuthorizerAddress, type(AG_IAuthorizer).interfaceId
        );

        _initiateAddModuleWithTimelock(newAuthorizerAddress);
        _initiateRemoveModuleWithTimelock(address(authorizer));
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function executeSetAuthorizer(AG_IAuthorizer newAuthorizer)
        external
        onlyOrchestratorAdmin
        updatingModuleAlreadyStarted(address(newAuthorizer))
        timelockExpired(address(newAuthorizer))
    {
        address newAuthorizerAddress = address(newAuthorizer);
        _enforcePrivilegedModuleInterfaceCheck(
            newAuthorizerAddress, type(AG_IAuthorizer).interfaceId
        );

        _executeRemoveModule(address(authorizer));

        // set timelock to inactive
        moduleAddressToTimelock[newAuthorizerAddress].timelockActive = false;
        // Use _commitAddModule directly as it doesnt need the authorization of the by now none existing Authorizer
        _commitAddModule(newAuthorizerAddress);

        authorizer = newAuthorizer;
        emit AuthorizerUpdated(newAuthorizerAddress);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function cancelAuthorizerUpdate(AG_IAuthorizer authorizer_)
        external
        onlyOrchestratorAdmin
    {
        _cancelModuleUpdate(address(authorizer));
        _cancelModuleUpdate(address(authorizer_));
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function initiateSetFundingManagerWithTimelock(VM_IVaultManager newFundingManager)
        external
        onlyOrchestratorAdmin
    {
        address newFundingManagerAddress = address(newFundingManager);

        _enforcePrivilegedModuleInterfaceCheck(
            newFundingManagerAddress, type(VM_IVaultManager).interfaceId
        );

        if (fundingManager.token() != newFundingManager.token()) {
            revert Orchestrator__MismatchedTokenForFundingManager(
                address(fundingManager.token()),
                address(newFundingManager.token())
            );
        } else {
            _initiateAddModuleWithTimelock(newFundingManagerAddress);
            _initiateRemoveModuleWithTimelock(address(fundingManager));
        }
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function executeSetFundingManager(VM_IVaultManager newFundingManager)
        external
        onlyOrchestratorAdmin
    {
        address newFundingManagerAddress = address(newFundingManager);

        _enforcePrivilegedModuleInterfaceCheck(
            newFundingManagerAddress, type(VM_IVaultManager).interfaceId
        );
        _executeRemoveModule(address(fundingManager));
        _executeAddModule(newFundingManagerAddress);
        fundingManager = newFundingManager;
        emit FundingManagerUpdated(newFundingManagerAddress);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function cancelFundingManagerUpdate(VM_IVaultManager fundingManager_)
        external
        onlyOrchestratorAdmin
    {
        _cancelModuleUpdate(address(fundingManager));
        _cancelModuleUpdate(address(fundingManager_));
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function initiateSetPaymentProcessorWithTimelock(PR_IPaymentProcessor newPaymentProcessor)
        external
        onlyOrchestratorAdmin
    {
        address newPaymentProcessorAddress = address(newPaymentProcessor);

        _enforcePrivilegedModuleInterfaceCheck(
            newPaymentProcessorAddress, type(PR_IPaymentProcessor).interfaceId
        );

        _initiateAddModuleWithTimelock(newPaymentProcessorAddress);
        _initiateRemoveModuleWithTimelock(address(paymentProcessor));
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function executeSetPaymentProcessor(PR_IPaymentProcessor newPaymentProcessor)
        external
        onlyOrchestratorAdmin
    {
        address newPaymentProcessorAddress = address(newPaymentProcessor);

        _enforcePrivilegedModuleInterfaceCheck(
            newPaymentProcessorAddress, type(PR_IPaymentProcessor).interfaceId
        );

        _executeRemoveModule(address(paymentProcessor));
        _executeAddModule(newPaymentProcessorAddress);
        paymentProcessor = newPaymentProcessor;
        emit PaymentProcessorUpdated(newPaymentProcessorAddress);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function cancelPaymentProcessorUpdate(PR_IPaymentProcessor paymentProcessor_)
        external
        onlyOrchestratorAdmin
    {
        _cancelModuleUpdate(address(paymentProcessor));
        _cancelModuleUpdate(address(paymentProcessor_));
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function cancelModuleUpdate(address module_) external {
        _enforceNonPrivilegedModuleInterfaceCheck(module_);
        _cancelModuleUpdate(module_);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function initiateAddModuleWithTimelock(address module_) external {
        _enforceNonPrivilegedModuleInterfaceCheck(module_);
        _initiateAddModuleWithTimelock(module_);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function initiateRemoveModuleWithTimelock(address module_)
        external
        onlyLogicModules(module_)
    {
        _initiateRemoveModuleWithTimelock(module_);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function executeAddModule(address module_) external {
        _enforceNonPrivilegedModuleInterfaceCheck(module_);
        _executeAddModule(module_);
    }

    /// @inheritdoc CP_IWorkflowCoordinator
    function executeRemoveModule(address module_)
        external
        onlyLogicModules(module_)
    {
        _executeRemoveModule(module_);
    }

    //--------------------------------------------------------------------------
    // Upstream Function Implementations

    /// @dev	Only addresses authorized via the {AG_IAuthorizer} instance can manage
    ///         modules.
    function __ModuleManager_isAuthorized(address who)
        internal
        view
        override(B_ModuleManager)
        returns (bool)
    {
        return authorizer.hasRole(authorizer.getAdminRole(), who);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice Enforces that the address is in fact a Module of the required type.
    /// @dev	The function reverts if the given address is not a module of the required type.
    /// @param  _contractAddr The address to be checked.
    /// @param  _privilegedInterfaceId The required interface id.
    function _enforcePrivilegedModuleInterfaceCheck(
        address _contractAddr,
        bytes4 _privilegedInterfaceId
    ) internal view {
        bytes4 moduleInterfaceId = type(CP_IModule).interfaceId;
        if (
            !ERC165Checker.supportsInterface(_contractAddr, moduleInterfaceId)
                || !ERC165Checker.supportsInterface(
                    _contractAddr, _privilegedInterfaceId
                )
        ) {
            revert Orchestrator__InvalidModuleType(_contractAddr);
        }
    }

    /// @dev	Internal function to enforce that the given module is not a privileged module.
    /// @param  _contractAddr The address of the module to be checked.
    function _enforceNonPrivilegedModuleInterfaceCheck(address _contractAddr)
        internal
        view
    {
        bytes4 moduleInterfaceId = type(CP_IModule).interfaceId;
        if (
            !ERC165Checker.supportsInterface(_contractAddr, moduleInterfaceId)
                || ERC165Checker.supportsInterface(
                    _contractAddr, type(AG_IAuthorizer).interfaceId
                )
                || ERC165Checker.supportsInterface(
                    _contractAddr, type(VM_IVaultManager).interfaceId
                )
                || ERC165Checker.supportsInterface(
                    _contractAddr, type(PR_IPaymentProcessor).interfaceId
                )
        ) {
            revert Orchestrator__InvalidModuleType(_contractAddr);
        }
    }

    //--------------------------------------------------------------------------
    // CP_IERC2771Context

    /// @inheritdoc B_IModuleManager
    /// @dev	Because we want to expose the `isTrustedForwarder` function from the {ERC2771Context} Contract in the
    ///         {CP_IWorkflowCoordinator} we have to override it here as the original openzeppelin version doesnt contain an
    ///         interface that we could use to expose it.
    function isTrustedForwarder(address forwarder)
        public
        view
        virtual
        override(B_IModuleManager, B_ModuleManager)
        returns (bool)
    {
        return B_ModuleManager.isTrustedForwarder(forwarder);
    }

    /// @inheritdoc B_IModuleManager
    function trustedForwarder()
        public
        view
        virtual
        override(B_IModuleManager, B_ModuleManager)
        returns (address)
    {
        return B_ModuleManager.trustedForwarder();
    }
}
