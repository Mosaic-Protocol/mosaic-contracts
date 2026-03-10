// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

interface CP_IModuleFactory {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice Given metadata invalid.
    error ModuleFactory__InvalidMetadata();

    /// @notice Given metadata invalid.
    error ModuleFactory__InvalidInitialRegistrationData();

    /// @notice Given beacon invalid.
    error ModuleFactory__InvalidMosaicBeacon();

    /// @notice Given metadata unregistered.
    error ModuleFactory__UnregisteredMetadata();

    /// @notice Given metadata already registered.
    error ModuleFactory__MetadataAlreadyRegistered();

    /// @notice Given module version is sunset.
    error ModuleFactory__ModuleIsSunset();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Event emitted when new beacon registered for metadata.
    /// @param  metadata The registered Metadata.
    /// @param  beacon The registered Beacon.
    event MetadataRegistered(
        CP_IModule.Metadata metadata, CP_IBeacon indexed beacon
    );

    /// @notice Event emitted when new module created for an {CP_WorkflowCoordinator}.
    /// @param  orchestrator The corresponding {CP_WorkflowCoordinator}.
    /// @param  module The created module instance.
    /// @param  metadata The registered metadata.
    event ModuleCreated(
        address indexed orchestrator,
        address indexed module,
        CP_IModule.Metadata metadata
    );

    /// @notice Event emitted when {CP_ProtocolAdmin} is set.
    /// @param  governor The address of the {CP_ProtocolAdmin}.
    event GovernorSet(address indexed governor);

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Returns the address of the {CP_TransactionReverter} contract.
    /// @return reverterAddress Returns the address of the {CP_TransactionReverter} contract.
    function reverter() external view returns (address);

    /// @notice Returns the {CP_ProtocolAdmin} contract address.
    /// @return govnernorAddress Returns the address of the {CP_ProtocolAdmin} contract.
    function governor() external view returns (address);

    /// @notice Creates a module instance identified by given `metadata` and initiates it.
    /// @param  metadata The module's `metadata`.
    /// @param  orchestrator The {CP_WorkflowCoordinator} instance of the module.
    /// @param  configData The configData of the module.
    /// @param  workflowConfig The configData of the workflow.
    /// @return moduleProxyAddress Returns the address of the created module proxy.
    function createAndInitModule(
        CP_IModule.Metadata memory metadata,
        CP_IWorkflowCoordinator orchestrator,
        bytes memory configData,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig
    ) external returns (address);

    /// @notice Creates a module proxy instance identified by given `metadata`.
    /// @param  metadata The module's metadata.
    /// @param  orchestrator The {CP_WorkflowCoordinator} instance of the module.
    /// @param  workflowConfig The configData of the workflow.
    /// @return Returns the address of the created module proxy.
    function createModuleProxy(
        CP_IModule.Metadata memory metadata,
        CP_IWorkflowCoordinator orchestrator,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig
    ) external returns (address);

    /// @notice Returns the {CP_IBeacon} instance registered and the `id` for given
    ///         `metadata`.
    /// @param  metadata The module's metadata.
    /// @return beacon The module's {CP_IBeacon} instance registered.
    /// @return id The metadata's id.
    function getBeaconAndId(CP_IModule.Metadata memory metadata)
        external
        view
        returns (CP_IBeacon, bytes32);

    /// @notice Returns the {CP_WorkflowCoordinator} address of a beacon proxy.
    /// @param  proxy The beacon proxy address.
    /// @return orchestratorAddress The corresponding {CP_WorkflowCoordinator} address for the provided proxy.
    function getOrchestratorOfProxy(address proxy)
        external
        view
        returns (address);

    /// @notice Registers metadata `metadata` with {CP_IBeacon} implementation
    ///         `beacon`.
    /// @dev	Only callable by owner.
    /// @param  metadata The module's metadata.
    /// @param  beacon The module's {CP_IBeacon} instance.
    function registerMetadata(
        CP_IModule.Metadata memory metadata,
        CP_IBeacon beacon
    ) external;
}
