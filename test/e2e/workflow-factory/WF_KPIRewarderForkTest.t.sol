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

// KPI Rewarder Interfaces
import {WF_IKPIRewarder} from "@wf/interfaces/WF_IKPIRewarder.sol";
import {PR_IKPIRewarderClient} from "@pr/interfaces/PR_IKPIRewarderClient.sol";
import {PR_IStakingClient} from "@pr/interfaces/PR_IStakingClient.sol";
import {PR_IOptimisticOracle} from "@pr/interfaces/PR_IOptimisticOracle.sol";

// Contracts
import {WF_KPIRewarder} from "@wf/WF_KPIRewarder.sol";
import {PR_KPIRewarderClient} from "@pr/PR_KPIRewarderClient.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

/**
 * @title KPI Rewarder Mainnet Fork Test
 *
 * @notice Fork test using real mainnet tokens and UMA Oracle.
 *         Tests the full KPI Rewarder workflow against actual deployed contracts.
 *
 * @dev Run with: RPC_URL=<your_rpc> forge test --match-contract WF_KPIRewarderForkTest -vvv (should be a mainnet rpc_url)
 *
 * @author Mosaic
 */
contract WF_KPIRewarderForkTest is E2ETest {
    // ==========================================================================
    // Mainnet Addresses
    // ==========================================================================

    // Tokens
    HelperConfig private helperConfig = new HelperConfig();
    address public WETH = helperConfig.getWeth();
    address public USDC = helperConfig.getUsdc();

    // UMA Optimistic Oracle V3
    address public UMA_ORACLE = helperConfig.getUmaOoV3();

    // Whales for funding
    address public WETH_WHALE = 0xF04a5cC80B1E94C69B48f5ee68a08CD2F09A7c3E;
    address public USDC_WHALE = 0x55FE002aefF02F77364de339a1292923A15844B8;

    // ==========================================================================
    // Test State
    // ==========================================================================

    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    address testUser1 = address(0xA11CE);
    address testUser2 = address(0x606);

    CP_IWorkflowCoordinator factoryOrchestrator;
    CP_IWorkflowCoordinator kpiRewarderOrchestrator;
    PR_IKPIRewarderClient kpiRewarder;

    uint64 constant ASSERTION_LIVENESS = 21_600; // 6 hours
    uint constant DEFAULT_BOND = 1 ether;

    bool skipTestsWithFailingRpc;

    // ==========================================================================
    // Setup
    // ==========================================================================

    function setUp() public override {
        // Fork mainnet
        string memory rpcUrl;
        try vm.envString("RPC_URL") returns (string memory url) {
            rpcUrl = url;
        } catch {
            console2.log("RPC_URL not found. Skipping fork tests.");
            skipTestsWithFailingRpc = true;
            return;
        }

        try vm.createSelectFork(rpcUrl) returns (uint) {}
        catch {
            console2.log("Failed to create fork. Skipping fork tests.");
            skipTestsWithFailingRpc = true;
            return;
        }

        console2.log("Forked mainnet at block:", block.number);
        console2.log(
            "WETH balance of whale:", IERC20(WETH).balanceOf(WETH_WHALE)
        );
        console2.log(
            "USDC balance of whale:", IERC20(USDC).balanceOf(USDC_WHALE)
        );

        // Setup E2E framework (deploys mosaic protocol contracts on the fork)
        super.setUp();

        // Fund test users with real tokens from whales
        _fundTestUsers();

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

    function _fundTestUsers() internal {
        // Fund testUser1 with WETH for oracle bonds
        vm.prank(WETH_WHALE);
        IERC20(WETH).transfer(testUser1, 10 ether);

        // Fund testUser2 with WETH for staking
        vm.prank(WETH_WHALE);
        IERC20(WETH).transfer(testUser2, 10 ether);

        // Fund testUser1 with USDC for rewards
        vm.prank(USDC_WHALE);
        IERC20(USDC).transfer(testUser1, 100_000e6);

        console2.log("testUser1 WETH:", IERC20(WETH).balanceOf(testUser1));
        console2.log("testUser2 WETH:", IERC20(WETH).balanceOf(testUser2));
        console2.log("testUser1 USDC:", IERC20(USDC).balanceOf(testUser1));
    }

    function _setupModules() internal {
        // FundingManager - Deposit Vault with USDC
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(USDC)
            )
        );

        // Authorizer - Roles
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

        // KPI Rewarder Factory
        setUpKPIRewarderFactory();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_WF_KPIRewarder,
                abi.encode(address(orchestratorFactory))
            )
        );

        // Register KPI Rewarder Client for child orchestrators
        setUpPR_KPIRewarderClient();
    }

    // ==========================================================================
    // Test Cases
    // ==========================================================================

    function test_fork_CreateKPIRewarderWithRealTokens() public {
        if (skipTestsWithFailingRpc) {
            vm.skip(true);
        }
        _createKPIRewarderInstance();

        assertTrue(
            address(kpiRewarderOrchestrator) != address(0),
            "Should create orchestrator"
        );
        assertTrue(
            address(kpiRewarder) != address(0),
            "Should find KPI Rewarder module"
        );

        console2.log("Created KPI Rewarder with:");
        console2.log("  Staking Token: WETH", WETH);
        console2.log("  Reward Token: USDC", USDC);
        console2.log("  Oracle: UMA OOv3", UMA_ORACLE);
    }

    function test_fork_CreateKPIWithRealUSDCRewards() public {
        if (skipTestsWithFailingRpc) {
            vm.skip(true);
        }
        _createKPIRewarderInstance();
        _createKPI();

        PR_IKPIRewarderClient.KPI memory kpi = kpiRewarder.getKPI(0);
        assertEq(kpi.numOfTranches, 3, "Should have 3 tranches");

        console2.log("KPI Created with USDC rewards!");
    }

    function test_fork_StakeRealWETH() public {
        if (skipTestsWithFailingRpc) {
            vm.skip(true);
        }
        _createKPIRewarderInstance();
        _createKPI();

        uint stakeAmount = 1 ether;
        uint balanceBefore = IERC20(WETH).balanceOf(testUser2);

        vm.startPrank(testUser2);
        IERC20(WETH).approve(address(kpiRewarder), stakeAmount);
        PR_IStakingClient(address(kpiRewarder)).stake(stakeAmount);
        vm.stopPrank();

        uint balanceAfter = IERC20(WETH).balanceOf(testUser2);
        assertEq(balanceBefore - balanceAfter, stakeAmount, "Should stake WETH");

        console2.log("Staked", stakeAmount, "WETH from mainnet whale funds!");
    }

    function test_fork_DepositRealWETHForOracleBond() public {
        if (skipTestsWithFailingRpc) {
            vm.skip(true);
        }
        _createKPIRewarderInstance();
        _createKPI();

        uint feeAmount = DEFAULT_BOND;

        vm.startPrank(testUser1);
        IERC20(WETH).approve(address(kpiRewarder), feeAmount);
        kpiRewarder.depositFeeFunds(feeAmount);
        vm.stopPrank();

        uint kpiRewarderBalance = IERC20(WETH).balanceOf(address(kpiRewarder));
        assertEq(
            kpiRewarderBalance, feeAmount, "Should deposit WETH for oracle fees"
        );

        console2.log("Deposited", feeAmount, "WETH for UMA Oracle bond!");
    }

    function test_fork_FullWorkflowWithRealAssets() public {
        if (skipTestsWithFailingRpc) {
            vm.skip(true);
        }
        // Create instance with real tokens
        _createKPIRewarderInstance();

        // Create KPI with USDC rewards
        _createKPI();

        // Stake real WETH
        uint stakeAmount = 1 ether;
        vm.startPrank(testUser2);
        IERC20(WETH).approve(address(kpiRewarder), stakeAmount);
        PR_IStakingClient(address(kpiRewarder)).stake(stakeAmount);
        vm.stopPrank();

        // Deposit real WETH for oracle bond
        vm.startPrank(testUser1);
        IERC20(WETH).approve(address(kpiRewarder), DEFAULT_BOND);
        kpiRewarder.depositFeeFunds(DEFAULT_BOND);
        vm.stopPrank();

        console2.log("===========================================");
        console2.log("Full Fork Test Complete!");
        console2.log("Used real WETH, USDC, and UMA Oracle address");
        console2.log("===========================================");
    }

    function test_fork_ClaimRewardsAfterOracleSettlement() public {
        if (skipTestsWithFailingRpc) {
            vm.skip(true);
        }

        _createKPIRewarderInstance();
        _createKPI();

        // Fund the orchestrator's funding manager with reward tokens (USDC)
        address fundingManager =
            address(kpiRewarderOrchestrator.fundingManager());
        vm.prank(USDC_WHALE);
        IERC20(USDC).transfer(fundingManager, 10_000e6);

        // Deposit WETH for oracle bond
        vm.startPrank(testUser1);
        IERC20(WETH).approve(address(kpiRewarder), DEFAULT_BOND);
        kpiRewarder.depositFeeFunds(DEFAULT_BOND);
        vm.stopPrank();

        // Stake WETH
        uint stakeAmount = 1 ether;
        vm.startPrank(testUser2);
        IERC20(WETH).approve(address(kpiRewarder), stakeAmount);
        PR_IStakingClient(address(kpiRewarder)).stake(stakeAmount);
        vm.stopPrank();

        bytes32 asserterRole =
            PR_KPIRewarderClient(address(kpiRewarder)).ASSERTER_ROLE();

        // Grant asserter role and post assertion
        vm.prank(testUser1);
        PR_KPIRewarderClient(address(kpiRewarder))
            .grantModuleRole(asserterRole, testUser1);

        // Let testUser1 post assertion and pay the bond
        vm.prank(testUser1);
        IERC20(WETH).approve(address(kpiRewarder), DEFAULT_BOND);
        vm.prank(testUser1);
        bytes32 assertionId = kpiRewarder.postAssertion(
            bytes32("KPI_DATA"),
            25_000, // Asserted value matching second tranche
            testUser1,
            0 // KPI index
        );

        // Fast-forward past liveness period
        vm.warp(block.timestamp + ASSERTION_LIVENESS + 1);

        // Settle the assertion on UMA Oracle
        PR_IOptimisticOracle(UMA_ORACLE).settleAssertion(assertionId);

        // Warp forward to allow rewards to accrue (reward duration is 1 second)
        vm.warp(block.timestamp + 2);

        // Check and claim rewards
        uint earned =
            PR_IStakingClient(address(kpiRewarder)).getEarned(testUser2);
        console2.log("Earned rewards:", earned);
        assertTrue(earned > 0, "Should have earned rewards");

        uint usdcBefore = IERC20(USDC).balanceOf(testUser2);

        vm.prank(testUser2);
        PR_IStakingClient(address(kpiRewarder)).claimRewards();

        uint usdcAfter = IERC20(USDC).balanceOf(testUser2);
        assertEq(usdcAfter - usdcBefore, earned, "Should receive USDC rewards");

        console2.log("===========================================");
        console2.log("Rewards claimed successfully!");
        console2.log("USDC received:", usdcAfter - usdcBefore);
        console2.log("===========================================");
    }

    // ==========================================================================
    // Helper Functions
    // ==========================================================================

    function _createKPIRewarderInstance() internal {
        address factoryAddress = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IKPIRewarder).interfaceId
        );
        WF_KPIRewarder factory = WF_KPIRewarder(factoryAddress);

        WF_IKPIRewarder.KPIWorkflowConfig memory config =
            WF_IKPIRewarder.KPIWorkflowConfig({
                stakingToken: WETH,
                rewardToken: USDC,
                oracleCurrency: WETH,
                defaultBond: DEFAULT_BOND,
                optimisticOracle: UMA_ORACLE,
                assertionLiveness: ASSERTION_LIVENESS
            });

        vm.startPrank(testUser1);
        (address orchestratorAddr,) = factory.createKPIWorkflow(config);
        vm.stopPrank();

        kpiRewarderOrchestrator = CP_IWorkflowCoordinator(orchestratorAddr);

        address kpiRewarderAddr = L_DependencyReceiver.findModuleByInterface(
            kpiRewarderOrchestrator, type(PR_IKPIRewarderClient).interfaceId
        );
        require(kpiRewarderAddr != address(0), "KPI Rewarder not found");
        kpiRewarder = PR_IKPIRewarderClient(kpiRewarderAddr);
    }

    function _createKPI() internal {
        uint[] memory trancheValues = new uint[](3);
        trancheValues[0] = 10_000;
        trancheValues[1] = 25_000;
        trancheValues[2] = 50_000;

        uint[] memory trancheRewards = new uint[](3);
        trancheRewards[0] = 100e6;
        trancheRewards[1] = 250e6;
        trancheRewards[2] = 500e6;

        vm.startPrank(testUser1);
        kpiRewarder.createKPI(true, trancheValues, trancheRewards);
        vm.stopPrank();
    }
}
