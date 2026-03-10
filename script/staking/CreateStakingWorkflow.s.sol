// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";

// Interfaces
import {WF_IStaking} from "@wf/interfaces/WF_IStaking.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Libraries
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title Create Staking Workflow Script
 *
 * @notice Script to create a new Staking Workflow instance using an existing factory.
 *
 * @author Mosaic
 */
contract CreateStakingWorkflow is MosaicScript {
    address public WETH = helperConfig.getWeth();
    address public USDC = helperConfig.getUsdc();

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        vm.startBroadcast();

        // Find the Factory Orchestrator
        address factoryOrchestrator =
            _findLatestOrchestratorWithInterface(type(WF_IStaking).interfaceId);

        require(factoryOrchestrator != address(0), "No Staking Factory found");
        console.log("Found Factory Orchestrator:", factoryOrchestrator);

        // Find the Factory Module inside it
        address factoryModule = L_DependencyReceiver.findModuleByInterface(
            CP_IWorkflowCoordinator(factoryOrchestrator),
            type(WF_IStaking).interfaceId
        );
        require(
            factoryModule != address(0),
            "No Factory Module found in Orchestrator"
        );
        console.log("Found Factory Module:", factoryModule);

        // Create the Staking Workflow
        WF_IStaking.StakingConfig memory config =
            WF_IStaking.StakingConfig({stakingToken: WETH, rewardToken: USDC});

        console.log("Creating Staking Workflow...");
        CP_IWorkflowCoordinator newOrchestrator =
            WF_IStaking(factoryModule).createStakingWorkflow(config);

        console.log("===========================================");
        console.log("Staking Workflow Created!");
        console.log("===========================================");
        console.log("Orchestrator:", address(newOrchestrator));
        console.log("Staking Token:", WETH);
        console.log("Reward Token:", USDC);
        console.log("===========================================");

        vm.stopBroadcast();
    }
}
