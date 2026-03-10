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
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {WF_IBounty} from "@wf/interfaces/WF_IBounty.sol";

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {WF_Bounty} from "@wf/WF_Bounty.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title Bounty Factory Deployment Script
 *
 * @notice Script to create an orchestrator workflow containing the WF_Bounty module.
 *         This script creates an orchestrator with the Bounty Factory as an optional module.
 *
 * @dev This script requires:
 *      - Deployed protocol infrastructure (CP_CoordinatorFactory, etc.)
 *      - WF_Bounty module already deployed and registered in ModuleFactory
 *
 * @author Mosaic
 */
contract BountyFactoryDeploy is MosaicScript, MetadataCollection {
    // Deployed addresses
    address public orchestrator;
    address public bountyFactory;

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        // Create a workflow with the Bounty Factory
        _createWorkflowWithBountyFactory();
    }

    function _createWorkflowWithBountyFactory() internal {
        console.log("===========================================");
        console.log("Creating Workflow with Bounty Factory...");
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

        // Bounty Factory as optional module
        CP_ICoordinatorFactory.ModuleConfig memory bountyFactoryConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_WF_Bounty,
                configData: abi.encode(
                    proxyDeployments["CP_CoordinatorFactory"]
                )
            });

        // Create array of optional modules
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](1);
        optionalModules[0] = bountyFactoryConfig;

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

        // Get the Bounty Factory module
        bountyFactory = L_DependencyReceiver.findModuleByInterface(
            newOrchestrator, type(WF_IBounty).interfaceId
        );

        vm.stopBroadcast();

        console.log("===========================================");
        console.log("Bounty Factory Deployment Complete!");
        console.log("===========================================");
        console.log("Orchestrator:", orchestrator);
        console.log("Bounty Factory:", bountyFactory);
        console.log("===========================================");
    }
}
