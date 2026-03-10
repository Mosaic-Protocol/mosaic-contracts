// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {PR_IKPIRewarderClient} from "@pr/interfaces/PR_IKPIRewarderClient.sol";
import {PR_IStakingClient} from "@pr/interfaces/PR_IStakingClient.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Libraries
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title InteractKPIRewarder Script
 *
 * @notice Demonstrates the full lifecycle of interacting with a deployed KPI Rewarder:
 *         1. Create a KPI with tranches
 *         2. Stake tokens
 *         3. Deposit fee funds
 *
 * @dev Requires a deployed KPI Rewarder instance (run CreateKPIRewarder.s.sol first)
 *
 * @author Mosaic
 */
contract InteractKPIRewarder is MosaicScript {
    // ==========================================================================
    // Constants
    address public WETH = helperConfig.getWeth();
    address public USDC = helperConfig.getUsdc();

    // ==========================================================================
    // State

    CP_IWorkflowCoordinator public kpiRewarderOrchestrator;
    PR_IKPIRewarderClient public kpiRewarder;
    AG_IAuthorizer public authorizer;

    // ==========================================================================
    // Main Entry Point

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        // Find the most recently created KPI Rewarder
        _findKPIRewarder();

        vm.startBroadcast();

        // Create a KPI
        _createKPI();

        vm.stopBroadcast();

        vm.startBroadcast();

        // Stake tokens
        _stakeTokens();

        // Deposit fee funds for the oracle
        _depositFeeFunds();

        vm.stopBroadcast();

        console.log("===========================================");
        console.log("Interaction Complete!");
        console.log("===========================================");
    }

    // ==========================================================================
    // Internal Functions

    function _findKPIRewarder() internal {
        console.log("===========================================");
        console.log("Finding KPI Rewarder...");
        console.log("===========================================");

        // Find orchestrator with KPI Rewarder module
        address orchAddr = _findLatestOrchestratorWithInterface(
            type(PR_IKPIRewarderClient).interfaceId
        );
        require(
            orchAddr != address(0),
            "No KPI Rewarder Orchestrator found. Run CreateKPIRewarder.s.sol first."
        );

        kpiRewarderOrchestrator = CP_IWorkflowCoordinator(orchAddr);

        // Find the KPI Rewarder module within the orchestrator
        address kpiRewarderAddr = L_DependencyReceiver.findModuleByInterface(
            kpiRewarderOrchestrator, type(PR_IKPIRewarderClient).interfaceId
        );
        require(kpiRewarderAddr != address(0), "KPI Rewarder module not found");

        kpiRewarder = PR_IKPIRewarderClient(kpiRewarderAddr);
        authorizer =
            AG_IAuthorizer(address(kpiRewarderOrchestrator.authorizer()));

        console.log("Orchestrator:", orchAddr);
        console.log("KPI Rewarder:", kpiRewarderAddr);
        console.log("Authorizer:", address(authorizer));
    }

    function _createKPI() internal {
        console.log("===========================================");
        console.log("Creating KPI...");
        console.log("===========================================");

        // Define tranches for KPI
        // Example: 3 tranches with escalating rewards
        uint[] memory trancheValues = new uint[](3);
        trancheValues[0] = 10_000; // Tranche 1 ends at 10,000
        trancheValues[1] = 25_000; // Tranche 2 ends at 25,000
        trancheValues[2] = 50_000; // Tranche 3 ends at 50,000

        uint[] memory trancheRewards = new uint[](3);
        trancheRewards[0] = 100 * 1e6; // 100 USDC for tranche 1
        trancheRewards[1] = 250 * 1e6; // 250 USDC for tranche 2
        trancheRewards[2] = 500 * 1e6; // 500 USDC for tranche 3

        bool continuous = true; // Enable partial rewards for incomplete tranches

        uint kpiNum =
            kpiRewarder.createKPI(continuous, trancheValues, trancheRewards);

        console.log("KPI Created! ID:", kpiNum);
        console.log("Total Rewards:", 850 * 1e6, "USDC (if all tranches met)");
    }

    function _stakeTokens() internal {
        console.log("===========================================");
        console.log("Staking Tokens...");
        console.log("===========================================");

        // Stake 1 WETH
        uint stakeAmount = 1 ether;

        // Approve the KPI Rewarder to spend WETH
        IERC20(WETH).approve(address(kpiRewarder), stakeAmount);

        // Stake
        PR_IStakingClient(address(kpiRewarder)).stake(stakeAmount);

        console.log("Staked:", stakeAmount, "wei of WETH");
    }

    function _depositFeeFunds() internal {
        console.log("===========================================");
        console.log("Depositing Fee Funds...");
        console.log("===========================================");

        // Deposit 5 WETH for oracle bond fees (defaultCurrency is WETH, defaultBond is 5 ETH)
        uint feeAmount = 5 ether;

        // Approve the KPI Rewarder to spend WETH for bond
        IERC20(WETH).approve(address(kpiRewarder), feeAmount);

        // Deposit
        kpiRewarder.depositFeeFunds(feeAmount);

        console.log("Deposited:", feeAmount, "wei of WETH for oracle fees");
    }
}
