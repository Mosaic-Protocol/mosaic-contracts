// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";

interface WF_IDependencies {
    function createOrchestratorWithDependencies(
        address orchestratorFactory,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig,
        CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig,
        CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig,
        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigs
    ) external returns (CP_IWorkflowCoordinator orchestrator);
}
