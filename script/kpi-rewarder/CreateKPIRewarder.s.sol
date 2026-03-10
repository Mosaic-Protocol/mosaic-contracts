// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";

// Interfaces
import {WF_IKPIRewarder} from "@wf/interfaces/WF_IKPIRewarder.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Libraries
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title Create KPI Rewarder Script
 *
 * @notice Script to create a new KPI Rewarder instance using an existing factory.
 *
 * @author Mosaic
 */
contract CreateKPIRewarder is MosaicScript {
    address public WETH = helperConfig.getWeth();
    address public USDC = helperConfig.getUsdc();
    address public UMA_OO_V3 = helperConfig.getUmaOoV3();

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        vm.startBroadcast();

        // Find the Factory Orchestrator
        address factoryOrchestrator = _findLatestOrchestratorWithInterface(
            type(WF_IKPIRewarder).interfaceId
        );

        require(
            factoryOrchestrator != address(0), "No KPI Rewarder Factory found"
        );
        console.log("Found Factory Orchestrator:", factoryOrchestrator);

        // Find the Factory Module inside it
        address factoryModule = L_DependencyReceiver.findModuleByInterface(
            CP_IWorkflowCoordinator(factoryOrchestrator),
            type(WF_IKPIRewarder).interfaceId
        );
        require(
            factoryModule != address(0),
            "No Factory Module found in Orchestrator"
        );
        console.log("Found Factory Module:", factoryModule);

        // Create the KPI Workflow
        WF_IKPIRewarder.KPIWorkflowConfig memory config =
            WF_IKPIRewarder.KPIWorkflowConfig({
                stakingToken: WETH,
                rewardToken: USDC,
                oracleCurrency: WETH,
                defaultBond: 5 ether,
                optimisticOracle: UMA_OO_V3,
                assertionLiveness: 21_600
            });

        console.log("Creating KPI Workflow...");
        (address newOrchestrator, address kpiRewarder) =
            WF_IKPIRewarder(factoryModule).createKPIWorkflow(config);

        console.log("===========================================");
        console.log("KPI Workflow Created!");
        console.log("===========================================");
        console.log("Orchestrator:", newOrchestrator);
        console.log("KPI Rewarder:", kpiRewarder);
        console.log("===========================================");

        vm.stopBroadcast();
    }
}
