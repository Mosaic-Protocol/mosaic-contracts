// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IModuleFactory,
    CP_IWorkflowCoordinator,
    CP_IModule
} from "@cp/interfaces/CP_IModuleFactory.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";
import {CP_IProtocolAdmin} from "@cp/interfaces/CP_IProtocolAdmin.sol";

// Internal Dependencies

import {CP_BeaconProxy} from "@cp/CP_BeaconProxy.sol";
import {
    CP_TransparentUpgradeableProxy
} from "@cp/CP_TransparentUpgradeableProxy.sol";
import {L_Metadata} from "@lib/L_Metadata.sol";

// External Interfaces
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

// External Dependencies
import {
    ERC2771ContextUpgradeable,
    ContextUpgradeable
} from "@oz-up/metatx/ERC2771ContextUpgradeable.sol";
import {
    Ownable2StepUpgradeable,
    Initializable
} from "@oz-up/access/Ownable2StepUpgradeable.sol";

/**
 * @title   Mosaic Module Factory
 *
 * @notice  Enables the creation and registration of Mosaic Modules,
 *          facilitating the deployment of module instances linked to specific beacons.
 *          Allows for configuration of modules starting state via provided deployment data.
 *
 * @dev     An owned factory for deploying modules.
 *          The owner can register module metadata's to an {CP_IBeacon}
 *          implementations. Note that a metadata's registered {CP_IBeacon}
 *          implementation can not be changed after registration!
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_ModuleFactory is
    CP_IModuleFactory,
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
        return interfaceId == type(CP_IModuleFactory).interfaceId
            || super.supportsInterface(interfaceId);
    }
    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev    Modifier to guarantee function is only callable with valid
    ///         metadata.
    modifier validMetadata(CP_IModule.Metadata memory data) {
        if (!L_Metadata.isValid(data)) {
            revert ModuleFactory__InvalidMetadata();
        }
        _;
    }

    /// @dev    Modifier to guarantee function is only callable with valid
    ///         {CP_IBeacon} instance and if the owner of the beacon.
    ///         is same as the {CP_ProtocolAdmin} of this contract.
    modifier validBeacon(CP_IBeacon beacon) {
        // Revert if beacon's implementation is zero address.
        if (
            beacon.implementation() == address(0)
                || beacon.getReverterAddress() != reverter
                || Ownable2StepUpgradeable(address(beacon)).owner() != governor
        ) {
            revert ModuleFactory__InvalidMosaicBeacon();
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @inheritdoc CP_IModuleFactory
    address public immutable reverter;

    /// @inheritdoc CP_IModuleFactory
    address public governor;

    /// @dev	Mapping of metadata identifier to {CP_IBeacon} instance.
    /// @dev	MetadataLib.identifier(metadata) => {CP_IBeacon}.
    mapping(bytes32 => CP_IBeacon) private _beacons;

    /// @dev	Mapping of proxy address to orchestrator address.
    /// @dev	moduleProxy => {CP_IWorkflowCoordinator}.
    mapping(address => address) private _orchestratorOfProxy;

    /// @dev	Maps a users address to a nonce used for the create2-based deployment.
    mapping(address => uint) private _deploymentNonces;

    /// @dev	Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Constructor & Initializer

    /// @notice The factories initializer function.
    /// @param  _reverter The address of the {CP_TransactionReverter} contract.
    /// @param  _trustedForwarder The address of the trusted forwarder contract.
    constructor(address _reverter, address _trustedForwarder)
        ERC2771ContextUpgradeable(_trustedForwarder)
    {
        _disableInitializers();
        reverter = _reverter;
    }

    /// @notice The factories initializer function.
    /// @param  _governor The address of the {CP_ProtocolAdmin} contract.
    /// @param  initialMetadataRegistration List of metadata that will be registered during the initialization.
    /// @param  initialMetadataRegistration List of {CP_IBeacon}s addresses that will be registered during the initialization.
    function init(
        address _governor,
        CP_IModule.Metadata[] memory initialMetadataRegistration,
        CP_IBeacon[] memory initialBeaconRegistration
    ) external initializer {
        __Ownable_init(_governor);
        governor = _governor;

        uint length = initialMetadataRegistration.length;
        if (length != initialBeaconRegistration.length) {
            revert ModuleFactory__InvalidInitialRegistrationData();
        }

        for (uint i = 0; i < length; i++) {
            _registerMetadata(
                initialMetadataRegistration[i], initialBeaconRegistration[i]
            );
        }

        CP_IProtocolAdmin(_governor)
            .moduleFactoryInitCallback(initialBeaconRegistration);

        emit GovernorSet(_governor);
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc CP_IModuleFactory
    function createAndInitModule(
        CP_IModule.Metadata memory metadata,
        CP_IWorkflowCoordinator orchestrator,
        bytes memory configData,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig
    ) external returns (address) {
        address proxy =
            createModuleProxy(metadata, orchestrator, workflowConfig);

        CP_IModule(proxy).init(orchestrator, metadata, configData);

        return proxy;
    }

    /// @inheritdoc CP_IModuleFactory
    function createModuleProxy(
        CP_IModule.Metadata memory metadata,
        CP_IWorkflowCoordinator orchestrator,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig
    ) public returns (address) {
        // Note that the metadata's validity is not checked because the
        // module's `init()` function does it anyway.

        CP_IBeacon beacon;
        (
            beacon, /*id*/
        ) = getBeaconAndId(metadata);

        if (address(beacon) == address(0)) {
            revert ModuleFactory__UnregisteredMetadata();
        }

        // Retrieve the currrent minor version of the beacon.
        (, uint minorVersion,) = beacon.version();

        // If the minor version is uint max, this module has been
        // sunset and can not be used for new workflows anymore.
        if (minorVersion == type(uint).max) {
            revert ModuleFactory__ModuleIsSunset();
        }

        address proxy;
        // If the workflow should fetch their updates themselves
        if (workflowConfig.independentUpdates) {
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

        _orchestratorOfProxy[proxy] = address(orchestrator);

        emit ModuleCreated(address(orchestrator), proxy, metadata);

        return proxy;
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @inheritdoc CP_IModuleFactory
    function getBeaconAndId(CP_IModule.Metadata memory metadata)
        public
        view
        returns (CP_IBeacon, bytes32)
    {
        bytes32 id = L_Metadata.identifier(metadata);

        return (_beacons[id], id);
    }

    /// @inheritdoc CP_IModuleFactory
    function getOrchestratorOfProxy(address proxy)
        public
        view
        returns (address)
    {
        return _orchestratorOfProxy[proxy];
    }

    //--------------------------------------------------------------------------
    // onlyOwner Functions

    /// @inheritdoc CP_IModuleFactory
    function registerMetadata(
        CP_IModule.Metadata memory metadata,
        CP_IBeacon beacon
    ) external virtual onlyOwner {
        _registerMetadata(metadata, beacon);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev	Internal function to register metadata.
    /// @param  metadata The metadata to register.
    /// @param  beacon The {CP_IBeacon} to register the metadata to.
    function _registerMetadata(
        CP_IModule.Metadata memory metadata,
        CP_IBeacon beacon
    ) internal validMetadata(metadata) validBeacon(beacon) {
        CP_IBeacon oldBeacon;
        bytes32 id;
        (oldBeacon, id) = getBeaconAndId(metadata);

        // Revert if metadata already registered for different beacon.
        if (address(oldBeacon) != address(0)) {
            revert ModuleFactory__MetadataAlreadyRegistered();
        }

        // Register Metadata for beacon.
        _beacons[id] = beacon;
        emit MetadataRegistered(metadata, beacon);
    }

    /// @dev	Internal function to generate a salt for the create2-based deployment flow.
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
