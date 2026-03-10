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
import {PR_IStakingClient} from "@pr/interfaces/PR_IStakingClient.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Libraries
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title InteractStaking Script
 *
 * @notice Demonstrates the full lifecycle of interacting with a deployed Staking Workflow:
 *         1. Stake tokens
 *         2. Check earned rewards
 *         3. Claim rewards
 *         4. Unstake tokens
 *
 * @dev Requires a deployed Staking Workflow (run CreateStakingWorkflow.s.sol first)
 *
 * @author Mosaic
 */
contract InteractStaking is MosaicScript {
    // ==========================================================================
    // Constants
    address public WETH = helperConfig.getWeth();

    // ==========================================================================
    // State

    CP_IWorkflowCoordinator public stakingOrchestrator;
    PR_IStakingClient public stakingModule;

    // ==========================================================================
    // Main Entry Point

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        // Find the most recently created Staking Workflow
        _findStakingWorkflow();

        vm.startBroadcast();

        // Stake tokens
        _stakeTokens();

        // Check earned rewards
        _checkEarned();

        vm.stopBroadcast();

        console.log("===========================================");
        console.log("Staking Interaction Complete!");
        console.log("===========================================");
    }

    // ==========================================================================
    // Internal Functions

    function _findStakingWorkflow() internal {
        console.log("===========================================");
        console.log("Finding Staking Workflow...");
        console.log("===========================================");

        // Find orchestrator with Staking module
        address orchAddr = _findLatestOrchestratorWithInterface(
            type(PR_IStakingClient).interfaceId
        );
        require(
            orchAddr != address(0),
            "No Staking Orchestrator found. Run CreateStakingWorkflow.s.sol first."
        );

        stakingOrchestrator = CP_IWorkflowCoordinator(orchAddr);

        // Find the Staking module within the orchestrator
        address stakingModuleAddr = L_DependencyReceiver.findModuleByInterface(
            stakingOrchestrator, type(PR_IStakingClient).interfaceId
        );
        require(stakingModuleAddr != address(0), "Staking module not found");

        stakingModule = PR_IStakingClient(stakingModuleAddr);

        console.log("Orchestrator:", orchAddr);
        console.log("Staking Module:", stakingModuleAddr);
    }

    function _stakeTokens() internal {
        console.log("===========================================");
        console.log("Staking Tokens...");
        console.log("===========================================");

        // Stake 1 WETH
        uint stakeAmount = 1 ether;

        // Check balance first
        uint balance = IERC20(WETH).balanceOf(deployer);
        if (balance < stakeAmount) {
            console.log("Insufficient WETH balance. Have:", balance);
            console.log("Need:", stakeAmount);
            return;
        }

        // Approve the staking module to spend WETH
        IERC20(WETH).approve(address(stakingModule), stakeAmount);

        // Stake
        stakingModule.stake(stakeAmount);

        console.log("Staked:", stakeAmount, "wei of WETH");
        console.log("New balance:", stakingModule.getBalance(deployer));
    }

    function _checkEarned() internal view {
        console.log("===========================================");
        console.log("Checking Earned Rewards...");
        console.log("===========================================");

        uint earned = stakingModule.getEarned(deployer);
        console.log("Earned rewards:", earned);
    }

    function claimRewards() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();
        _findStakingWorkflow();

        vm.startBroadcast();

        console.log("===========================================");
        console.log("Claiming Rewards...");
        console.log("===========================================");

        uint earnedBefore = stakingModule.getEarned(deployer);
        console.log("Earned before claim:", earnedBefore);

        stakingModule.claimRewards();

        console.log("Rewards claimed!");

        vm.stopBroadcast();
    }

    function unstake(uint amount) external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();
        _findStakingWorkflow();

        vm.startBroadcast();

        console.log("===========================================");
        console.log("Unstaking Tokens...");
        console.log("===========================================");

        uint balanceBefore = stakingModule.getBalance(deployer);
        console.log("Staked balance before:", balanceBefore);

        stakingModule.unstake(amount);

        uint balanceAfter = stakingModule.getBalance(deployer);
        console.log("Staked balance after:", balanceAfter);
        console.log("Unstaked:", amount);

        vm.stopBroadcast();
    }
}
