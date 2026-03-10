// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";
import {HelperConfig} from "script/utils/HelperConfig.s.sol";

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Staking Factory Interfaces
import {WF_IStaking} from "@wf/interfaces/WF_IStaking.sol";
import {PR_IStakingClient} from "@pr/interfaces/PR_IStakingClient.sol";

// Contracts
import {WF_Staking} from "@wf/WF_Staking.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

/**
 * @title WF_Staking E2E Test
 *
 * @notice Tests the complete workflow of creating and using staking workflows.
 *         Supports both fork mode (with real mainnet tokens) and mock mode.
 *
 * @dev Run modes:
 *      - Mock mode: forge test --match-contract WF_StakingE2E -vvv
 *      - Fork mode: RPC_URL=<mainnet_rpc> forge test --match-contract WF_StakingE2E -vvv
 *
 * @author Mosaic
 */
contract WF_StakingE2E is E2ETest {
    // ==========================================================================
    // Mainnet Addresses (used in fork mode)
    // ==========================================================================
    HelperConfig private helperConfig = new HelperConfig();
    address public WETH = helperConfig.getWeth();
    address public USDC = helperConfig.getUsdc();
    address public WETH_WHALE = 0xF04a5cC80B1E94C69B48f5ee68a08CD2F09A7c3E;
    address public USDC_WHALE = 0x55FE002aefF02F77364de339a1292923A15844B8;

    // ==========================================================================
    // Test State
    // ==========================================================================

    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    address testUser1 = address(0xA11CE);
    address testUser2 = address(0x606);

    CP_IWorkflowCoordinator factoryOrchestrator;
    CP_IWorkflowCoordinator stakingOrchestrator;
    PR_IStakingClient stakingModule;

    // Tokens (either real or mock depending on mode)
    address stakingToken;
    address rewardToken;

    // Test parameters
    uint constant REWARD_AMOUNT = 1000e6; // Works for both 6 and 18 decimals
    uint constant REWARD_DURATION = 30 days;

    // Mode flags
    bool isForkMode;

    // ==========================================================================
    // Setup
    // ==========================================================================

    function setUp() public override {
        // Try to fork mainnet
        try vm.envString("RPC_URL") returns (string memory rpcUrl) {
            if (bytes(rpcUrl).length > 0) {
                try vm.createSelectFork(rpcUrl) returns (uint) {
                    isForkMode = true;
                    console2.log("Running in FORK mode with real tokens");
                    console2.log("Forked at block:", block.number);
                } catch {
                    console2.log("Fork failed, using MOCK mode");
                }
            }
        } catch {}

        // Setup E2E framework
        super.setUp();

        if (isForkMode) {
            _setupForkMode();
        } else {
            _setupMockMode();
        }

        // Setup modules for factory orchestrator
        _setupModules();

        // Create the factory orchestrator
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        factoryOrchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        console2.log("Factory Orchestrator:", address(factoryOrchestrator));
    }

    function _setupForkMode() internal {
        stakingToken = WETH;
        rewardToken = USDC;

        // Fund test users from whales
        vm.prank(WETH_WHALE);
        IERC20(WETH).transfer(testUser1, 10 ether);

        vm.prank(WETH_WHALE);
        IERC20(WETH).transfer(testUser2, 10 ether);

        vm.prank(USDC_WHALE);
        IERC20(USDC).transfer(testUser1, 100_000e6);

        console2.log("testUser1 WETH:", IERC20(WETH).balanceOf(testUser1));
        console2.log("testUser1 USDC:", IERC20(USDC).balanceOf(testUser1));
    }

    function _setupMockMode() internal {
        console2.log("Running in MOCK mode");

        ERC20Mock _stakingToken = new ERC20Mock("Staking Token", "STK");
        ERC20Mock _rewardToken = new ERC20Mock("Reward Token", "RWD");

        stakingToken = address(_stakingToken);
        rewardToken = address(_rewardToken);

        // Mint tokens for test users
        _stakingToken.mint(testUser1, 100 ether);
        _stakingToken.mint(testUser2, 100 ether);
        _rewardToken.mint(testUser1, 100_000 ether);
    }

    function _setupModules() internal {
        // FundingManager
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(rewardToken)
            )
        );

        // Authorizer
        setUpRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Roles, abi.encode(testUser1)
            )
        );

        // PaymentProcessor
        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, abi.encode("")
            )
        );

        // Staking Factory
        setUpStakingFactory();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_WF_Staking, abi.encode(address(orchestratorFactory))
            )
        );

        // Register Staking Client for child orchestrators
        setUpPR_StakingClient();
    }

    // ==========================================================================
    // Test Cases
    // ==========================================================================

    function test_CreateStakingWorkflow() public {
        _createStakingWorkflow();

        assertTrue(
            address(stakingOrchestrator) != address(0),
            "Should create orchestrator"
        );
        assertTrue(
            address(stakingModule) != address(0), "Should find staking module"
        );

        console2.log("Created Staking Workflow");
        console2.log("  Staking Token:", stakingToken);
        console2.log("  Reward Token:", rewardToken);
    }

    function test_StakeTokens() public {
        _createStakingWorkflow();

        uint stakeAmount = isForkMode ? 1 ether : 100 ether;

        // Fund testUser2 if in mock mode
        if (!isForkMode) {
            ERC20Mock(stakingToken).mint(testUser2, stakeAmount);
        }

        uint balanceBefore = IERC20(stakingToken).balanceOf(testUser2);

        vm.startPrank(testUser2);
        IERC20(stakingToken).approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        uint balanceAfter = IERC20(stakingToken).balanceOf(testUser2);
        assertEq(
            balanceBefore - balanceAfter, stakeAmount, "Should stake tokens"
        );

        console2.log("Staked", stakeAmount, "tokens!");
    }

    function test_EarnRewards() public {
        _createStakingWorkflow();

        uint stakeAmount = isForkMode ? 1 ether : 100 ether;

        if (!isForkMode) {
            ERC20Mock(stakingToken).mint(testUser2, stakeAmount);
        }

        vm.startPrank(testUser2);
        IERC20(stakingToken).approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        vm.warp(block.timestamp + REWARD_DURATION / 2);

        uint earned = stakingModule.getEarned(testUser2);
        assertTrue(earned > 0, "Should earn rewards");

        console2.log("Earned rewards:", earned);
    }

    function test_ClaimRewards() public {
        _createStakingWorkflow();

        uint stakeAmount = isForkMode ? 1 ether : 100 ether;

        if (!isForkMode) {
            ERC20Mock(stakingToken).mint(testUser2, stakeAmount);
        }

        vm.startPrank(testUser2);
        IERC20(stakingToken).approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        vm.warp(block.timestamp + REWARD_DURATION);

        uint earnedBefore = stakingModule.getEarned(testUser2);

        vm.prank(testUser2);
        stakingModule.claimRewards();

        uint balanceAfter = IERC20(rewardToken).balanceOf(testUser2);
        assertEq(balanceAfter, earnedBefore, "Should receive rewards");

        console2.log("Claimed rewards:", balanceAfter);
    }

    function test_Unstake() public {
        _createStakingWorkflow();

        uint stakeAmount = isForkMode ? 1 ether : 100 ether;

        if (!isForkMode) {
            ERC20Mock(stakingToken).mint(testUser2, stakeAmount);
        }

        vm.startPrank(testUser2);
        IERC20(stakingToken).approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        vm.warp(block.timestamp + REWARD_DURATION / 2);

        uint balanceBefore = IERC20(stakingToken).balanceOf(testUser2);

        vm.prank(testUser2);
        stakingModule.unstake(stakeAmount);

        uint balanceAfter = IERC20(stakingToken).balanceOf(testUser2);
        assertEq(
            balanceAfter - balanceBefore, stakeAmount, "Should unstake tokens"
        );

        console2.log("Unstaked", stakeAmount, "tokens!");
    }

    function test_FullWorkflow() public {
        _createStakingWorkflow();

        uint stakeAmount = isForkMode ? 1 ether : 100 ether;

        if (!isForkMode) {
            ERC20Mock(stakingToken).mint(testUser2, stakeAmount);
        }

        // Stake
        vm.startPrank(testUser2);
        IERC20(stakingToken).approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Fast forward
        vm.warp(block.timestamp + REWARD_DURATION);

        // Claim rewards
        vm.prank(testUser2);
        stakingModule.claimRewards();

        uint rewardBalance = IERC20(rewardToken).balanceOf(testUser2);

        // Unstake
        vm.prank(testUser2);
        stakingModule.unstake(stakeAmount);

        uint stakingBalance = IERC20(stakingToken).balanceOf(testUser2);

        assertTrue(rewardBalance > 0, "Should receive rewards");

        console2.log("==========================================");
        console2.log(
            isForkMode
                ? "Full FORK Staking Workflow Complete!"
                : "Full MOCK Staking Workflow Complete!"
        );
        console2.log("Staked and unstaked:", stakeAmount);
        console2.log("Rewards earned:", rewardBalance);
        console2.log("==========================================");
    }

    function test_RevertInvalidStakingToken() public {
        address factoryAddress = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IStaking).interfaceId
        );

        WF_IStaking factory = WF_IStaking(factoryAddress);

        WF_IStaking.StakingConfig memory config = WF_IStaking.StakingConfig({
            stakingToken: address(0), rewardToken: rewardToken
        });

        vm.expectRevert(WF_IStaking.WF_Staking__InvalidStakingToken.selector);
        vm.prank(testUser1);
        factory.createStakingWorkflow(config);
    }

    // ==========================================================================
    // Helper Functions
    // ==========================================================================

    function _createStakingWorkflow() internal {
        address factoryAddress = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IStaking).interfaceId
        );
        WF_Staking factory = WF_Staking(factoryAddress);

        WF_IStaking.StakingConfig memory config = WF_IStaking.StakingConfig({
            stakingToken: stakingToken, rewardToken: rewardToken
        });

        vm.prank(testUser1);
        stakingOrchestrator = factory.createStakingWorkflow(config);

        address stakingModuleAddr = L_DependencyReceiver.findModuleByInterface(
            stakingOrchestrator, type(PR_IStakingClient).interfaceId
        );
        require(stakingModuleAddr != address(0), "Staking module not found");
        stakingModule = PR_IStakingClient(stakingModuleAddr);

        // Fund and set rewards
        address fundingManager = address(stakingOrchestrator.fundingManager());

        if (isForkMode) {
            vm.prank(testUser1);
            IERC20(rewardToken).transfer(fundingManager, REWARD_AMOUNT);
        } else {
            vm.prank(testUser1);
            ERC20Mock(rewardToken).mint(fundingManager, REWARD_AMOUNT);
        }

        vm.prank(testUser1);
        stakingModule.setRewards(REWARD_AMOUNT, REWARD_DURATION);
    }
}
