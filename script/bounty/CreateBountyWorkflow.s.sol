// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";

// Interfaces
import {WF_IBounty} from "@wf/interfaces/WF_IBounty.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Libraries
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title Create Bounty Workflow Script
 *
 * @notice Script to create a new Bounty workflow instance using an existing factory.
 *
 * @author Mosaic
 */
contract CreateBountyWorkflow is MosaicScript {
    address public USDC = helperConfig.getUsdc();

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        vm.startBroadcast();

        // Find the Factory Orchestrator
        address factoryOrchestrator =
            _findLatestOrchestratorWithInterface(type(WF_IBounty).interfaceId);

        require(factoryOrchestrator != address(0), "No Bounty Factory found");
        console.log("Found Factory Orchestrator:", factoryOrchestrator);

        // Find the Factory Module inside it
        address factoryModule = L_DependencyReceiver.findModuleByInterface(
            CP_IWorkflowCoordinator(factoryOrchestrator),
            type(WF_IBounty).interfaceId
        );
        require(
            factoryModule != address(0),
            "No Factory Module found in Orchestrator"
        );
        console.log("Found Factory Module:", factoryModule);

        // Create the Bounty Workflow
        WF_IBounty.BountyWorkflowConfig memory config =
            WF_IBounty.BountyWorkflowConfig({paymentToken: USDC});

        console.log("Creating Bounty Workflow...");
        (address newOrchestrator, address bountyClient) =
            WF_IBounty(factoryModule).createBountyWorkflow(config);

        console.log("===========================================");
        console.log("Bounty Workflow Created!");
        console.log("===========================================");
        console.log("Orchestrator:", newOrchestrator);
        console.log("Bounty Client:", bountyClient);
        console.log("===========================================");

        vm.stopBroadcast();
    }
}
