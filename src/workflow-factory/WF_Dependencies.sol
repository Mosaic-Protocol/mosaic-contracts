// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {WF_IDependencies} from "@wf/interfaces/WF_IDependencies.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// External Interfaces
import {IERC165} from "forge-std/interfaces/IERC165.sol";

contract WF_Dependencies is WF_IDependencies {
    function createOrchestratorWithDependencies(
        address orchestratorFactory_,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig,
        CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig,
        CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig,
        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigs
    ) public virtual returns (CP_IWorkflowCoordinator orchestrator) {
        orchestrator = CP_ICoordinatorFactory(orchestratorFactory_)
            .createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                moduleConfigs
            );

        address[] memory modules = orchestrator.listModules();
        for (uint i = 0; i < modules.length; i++) {
            if (IERC165(modules[i])
                    .supportsInterface(type(B_IDependencyReceiver).interfaceId))
            {
                B_IDependencyReceiver dependencyReceiver =
                    B_IDependencyReceiver(modules[i]);
                address[] memory dependencies =
                    L_DependencyReceiver.findAllDependencies(
                        dependencyReceiver, orchestrator
                    );
                dependencyReceiver.supplyDependencies(dependencies);
            }
        }
    }
}
