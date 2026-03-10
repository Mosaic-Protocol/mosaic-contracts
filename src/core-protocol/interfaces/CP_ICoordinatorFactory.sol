// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

interface CP_ICoordinatorFactory {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice The provided beacon address doesnt support the interface {CP_IBeacon}.
    error OrchestratorFactory__InvalidBeacon();

    /// @notice Given id is invalid.
    error OrchestratorFactory__InvalidId();

    /// @notice The module's data arrays length mismatch.
    error OrchestratorFactory__ModuleDataLengthMismatch();

    /// @notice The orchestrator admin is address(0).
    error OrchestratorFactory__OrchestratorAdminIsInvalid();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Event emitted when a new {CP_WorkflowCoordinator} is created.
    /// @param  orchestratorId The id of the {CP_WorkflowCoordinator}.
    /// @param  orchestratorAddress The address of the {Orchestrator.
    event OrchestratorCreated(
        uint indexed orchestratorId, address indexed orchestratorAddress
    );

    /// @notice Event emitted when a new {CP_CoordinatorFactory} is initialized.
    /// @param  beacon The address of the {CP_IBeacon} associated with the factory.
    /// @param  moduleFactory The address of the {CP_ModuleFactory}.
    event OrchestratorFactoryInitialized(
        address indexed beacon, address indexed moduleFactory
    );

    //--------------------------------------------------------------------------
    // Structs

    /// @notice Struct used to store information about a workflow configuration.
    /// @dev	When the `independentUpdates` is true, the `independentUpdateAdmin` will be disregarded.
    /// @param  independentUpdates bool wether the workflow should use the independent proxy structure.
    ///                           In case of true it will not use the standard beacon proxy structure.
    /// @param  independentUpdateAdmin The address that will be assigned the admin role of the independent update proxy.
    ///                               Will be disregarded in case `independentUpdates` is false.
    struct WorkflowConfig {
        bool independentUpdates;
        address independentUpdateAdmin;
    }

    /// @notice Struct used to store information about a module configuration.
    /// @param  metadata The module's metadata.
    /// @param  configData Variable config data for specific module implementations.
    struct ModuleConfig {
        CP_IModule.Metadata metadata;
        bytes configData;
    }

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Creates a new {CP_WorkflowCoordinator}.
    /// @param  workflowConfig The workflow's config data.
    /// @param  fundingManagerConfig The config data for the orchestrator's {VM_IVaultManager}
    ///                             instance.
    /// @param  authorizerConfig The config data for the {CP_WorkflowCoordinator}'s {AG_IAuthorizer}
    ///                         instance.
    /// @param  paymentProcessorConfig The config data for the orchestrator's
    ///                               {IPaymentProcessor} instance.
    /// @param  moduleConfigs Variable length set of optional module's config
    ///                      data.
    /// @return CreatedOrchestrator Returns the created orchestrator instance
    function createOrchestrator(
        WorkflowConfig memory workflowConfig,
        ModuleConfig memory fundingManagerConfig,
        ModuleConfig memory authorizerConfig,
        ModuleConfig memory paymentProcessorConfig,
        ModuleConfig[] memory moduleConfigs
    ) external returns (CP_IWorkflowCoordinator);

    /// @notice Returns the {CP_IWorkflowCoordinator} {CP_IBeacon} address.
    /// @return OrchestratorImplementationBeacon The {CP_IBeacon} of the {CP_WorkflowCoordinator} Implementation.
    function beacon() external view returns (CP_IBeacon);

    /// @notice Returns the {CP_IModuleFactory} implementation address.
    /// @return ModuleFactoryAddress The address of the linked {CP_ModuleFactory}.
    function moduleFactory() external view returns (address);

    /// @notice Returns the {CP_IWorkflowCoordinator} address that corresponds to the given id.
    /// @param  id The requested orchestrator's id.
    /// @return orchestratorAddress The address of the corresponding {CP_WorkflowCoordinator}.
    function getOrchestratorByID(uint id) external view returns (address);

    /// @notice Returns the counter of the current {CP_WorkflowCoordinator} id.
    /// @return id The id of the next created {CP_WorkflowCoordinator}.
    function getOrchestratorIDCounter() external view returns (uint);
}
