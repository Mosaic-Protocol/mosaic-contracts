// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {WF_IKPIRewarder} from "@wf/interfaces/WF_IKPIRewarder.sol";

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title KPI Rewarder Factory Deployment Script
 *
 * @notice Script to create a workflow containing the KPI Rewarder Factory.
 *         This script:
 *         1. Creates an orchestrator with the KPI Rewarder Factory as an optional module
 *
 * @dev This script requires:
 *      - Deployed protocol infrastructure (CP_CoordinatorFactory, etc.)
 *      - WF_KPIRewarder module registered in ModuleFactory (done via DeploymentScript)
 *
 * @author Mosaic
 */
contract KPIRewarderFactoryDeploy is MosaicScript, MetadataCollection {
    // Deployed addresses
    address public orchestrator;
    address public kpiRewarderFactory;

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        // Create a workflow with the KPI Rewarder Factory
        _createWorkflowWithKPIRewarderFactory();
    }

    function _createWorkflowWithKPIRewarderFactory() internal {
        console.log("===========================================");
        console.log("Creating Workflow with KPI Rewarder Factory...");
        console.log("===========================================");

        vm.startBroadcast();

        // Create workflow configuration
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        // Create authorizer configuration (required module)
        CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_AG_Roles,
                configData: abi.encode(deployer) // Initial admin
            });

        // Create funding manager configuration (required module)
        CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_VM_DepositVault,
                configData: abi.encode(address(0)) // No token needed for factory workflow
            });

        // Create payment processor configuration (required module)
        CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_SimplePaymentProcessor,
                configData: abi.encode()
            });

        // KPI Rewarder Factory as optional module
        CP_ICoordinatorFactory.ModuleConfig memory kpiFactoryConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_WF_KPIRewarder,
                configData: abi.encode(
                    proxyDeployments["CP_CoordinatorFactory"]
                )
            });

        // Create array of optional modules
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](1);
        optionalModules[0] = kpiFactoryConfig;

        // Create the workflow
        CP_IWorkflowCoordinator newOrchestrator = CP_CoordinatorFactory(
                proxyDeployments["CP_CoordinatorFactory"]
            )
            .createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                optionalModules
            );

        orchestrator = address(newOrchestrator);

        // Get the KPI Rewarder Factory module
        kpiRewarderFactory = L_DependencyReceiver.findModuleByInterface(
            newOrchestrator, type(WF_IKPIRewarder).interfaceId
        );

        vm.stopBroadcast();

        console.log("===========================================");
        console.log("KPI Rewarder Factory Deployment Complete!");
        console.log("===========================================");
        console.log("Orchestrator:", orchestrator);
        console.log("KPI Rewarder Factory:", kpiRewarderFactory);
        console.log("===========================================");
    }
}
