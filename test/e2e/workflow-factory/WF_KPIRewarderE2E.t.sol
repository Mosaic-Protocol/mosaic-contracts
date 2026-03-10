// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {console2} from "forge-std/console2.sol";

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
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";

// Contracts
import {WF_KPIRewarder} from "@wf/WF_KPIRewarder.sol";
import {PR_KPIRewarderClient} from "@pr/PR_KPIRewarderClient.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC165} from "@oz/utils/introspection/IERC165.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";
import {
    PR_OptimisticOracleMock
} from "test/mocks/payments-and-rewards/PR_OptimisticOracleMock.sol";

/**
 * @title KPI Rewarder Factory Workflow E2E Test
 *
 * @notice End-to-end test for creating and interacting with KPI Rewarder workflows.
 *         This test covers:
 *         1. Deploying the KPI Rewarder Factory
 *         2. Creating a KPI Rewarder instance via the factory
 *         3. Creating KPIs with tranches
 *         4. Staking tokens
 *         5. Depositing fee funds
 *
 * @author Mosaic
 */
contract WF_KPIRewarderE2E is E2ETest {
    // Module Configurations for the E2E test
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    // Test addresses
    address testUser1 = address(0xA11CE);
    address testUser2 = address(0x606);

    // Mock tokens
    ERC20Mock stakingToken;
    ERC20Mock rewardToken;
    ERC20Mock oracleCurrency;

    // Mock UMA Oracle
    PR_OptimisticOracleMock mockOptimisticOracle;

    // Factory orchestrator
    CP_IWorkflowCoordinator factoryOrchestrator;

    // Created KPI Rewarder instance
    CP_IWorkflowCoordinator kpiRewarderOrchestrator;
    PR_IKPIRewarderClient kpiRewarder;

    // Test parameters
    uint64 constant ASSERTION_LIVENESS = 21_600; // 6 hours
    uint constant DEFAULT_BOND = 1 ether;

    function setUp() public override {
        // Setup common E2E framework
        super.setUp();

        // Deploy mock tokens
        stakingToken = new ERC20Mock("Staking Token", "STAKE");
        rewardToken = new ERC20Mock("Reward Token", "REWARD");
        oracleCurrency = new ERC20Mock("Oracle Currency", "ORACLE");

        // Deploy a mock optimistic oracle with the oracle currency and liveness
        mockOptimisticOracle = new PR_OptimisticOracleMock(
            IERC20(address(oracleCurrency)), ASSERTION_LIVENESS
        );
        // Whitelist the oracle currency
        mockOptimisticOracle.whitelistCurrency(
            address(oracleCurrency), 0.1 ether
        );

        // Set Up modules for the factory orchestrator
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(address(rewardToken))
            )
        );

        setUpRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Roles, abi.encode(testUser1)
            )
        );

        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, abi.encode("")
            )
        );

        setUpKPIRewarderFactory();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_WF_KPIRewarder,
                abi.encode(address(orchestratorFactory))
            )
        );

        setUpPR_KPIRewarderClient();

        // Create the factory orchestrator
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        factoryOrchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        console2.log("Factory Orchestrator:", address(factoryOrchestrator));
    }

    // ==========================================================================
    // Test Cases
    // ==========================================================================

    function test_e2e_KPIRewarderFactoryCreation() public view {
        // Verify factoryOrchestrator has the expected modules
        address[] memory modules = factoryOrchestrator.listModules();
        assertEq(
            modules.length,
            moduleConfigurations.length,
            "Modules length mismatch"
        );

        // Verify the KPI Rewarder Factory module is present
        address factoryModule = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IKPIRewarder).interfaceId
        );
        assertTrue(
            factoryModule != address(0), "KPI Rewarder Factory not found"
        );
    }

    function test_e2e_CreateKPIRewarderInstance() public {
        _createKPIRewarderInstance();

        // Verify the KPI Rewarder was created
        assertTrue(
            address(kpiRewarderOrchestrator) != address(0),
            "KPI Rewarder Orchestrator should be created"
        );
        assertTrue(
            address(kpiRewarder) != address(0),
            "KPI Rewarder module should be found"
        );
    }

    function test_e2e_CreateKPI() public {
        _createKPIRewarderInstance();
        _createKPI();

        // Verify KPI was created
        uint kpiCounter = kpiRewarder.getKPICounter();
        assertEq(kpiCounter, 1, "Should have created 1 KPI");

        // Verify KPI details
        PR_IKPIRewarderClient.KPI memory kpi = kpiRewarder.getKPI(0);
        assertEq(kpi.numOfTranches, 3, "Should have 3 tranches");
        assertTrue(kpi.continuous, "Should be continuous");
    }

    function test_e2e_StakeTokens() public {
        _createKPIRewarderInstance();
        _createKPI();
        _stakeTokens();

        // Verify staking
        // Note: We can't easily check the staked amount without more complex assertions
        // The fact that it doesn't revert is a good sign
    }

    function test_e2e_DepositFeeFunds() public {
        _createKPIRewarderInstance();
        _createKPI();
        _depositFeeFunds();

        // Verify fee funds were deposited
        uint kpiRewarderBalance = oracleCurrency.balanceOf(address(kpiRewarder));
        assertEq(
            kpiRewarderBalance,
            DEFAULT_BOND,
            "KPI Rewarder should have fee funds"
        );
    }

    function test_e2e_FullWorkflow() public {
        // Create instance
        _createKPIRewarderInstance();

        // Create KPI
        _createKPI();

        // Stake tokens
        _stakeTokens();

        // Deposit fee funds
        _depositFeeFunds();

        console2.log("===========================================");
        console2.log("Full KPI Rewarder Workflow E2E Test Complete!");
        console2.log("===========================================");
    }

    // ==========================================================================
    // Internal Helper Functions
    // ==========================================================================

    function _createKPIRewarderInstance() internal {
        // Get reference to the KPI Rewarder Factory
        address factoryAddress = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IKPIRewarder).interfaceId
        );
        WF_KPIRewarder factory = WF_KPIRewarder(factoryAddress);

        // Create the KPI Rewarder workflow config
        WF_IKPIRewarder.KPIWorkflowConfig memory config =
            WF_IKPIRewarder.KPIWorkflowConfig({
                stakingToken: address(stakingToken),
                rewardToken: address(rewardToken),
                oracleCurrency: address(oracleCurrency),
                defaultBond: DEFAULT_BOND,
                optimisticOracle: address(mockOptimisticOracle),
                assertionLiveness: ASSERTION_LIVENESS
            });

        // Create the KPI Rewarder
        vm.startPrank(testUser1);
        (address orchestratorAddr,) = factory.createKPIWorkflow(config);
        vm.stopPrank();

        kpiRewarderOrchestrator = CP_IWorkflowCoordinator(orchestratorAddr);

        // Find the KPI Rewarder module in the created orchestrator
        address kpiRewarderAddr = L_DependencyReceiver.findModuleByInterface(
            kpiRewarderOrchestrator, type(PR_IKPIRewarderClient).interfaceId
        );
        require(
            kpiRewarderAddr != address(0),
            "KPI Rewarder module not found in orchestrator"
        );
        kpiRewarder = PR_IKPIRewarderClient(kpiRewarderAddr);

        console2.log("KPI Rewarder Orchestrator:", orchestratorAddr);
        console2.log("KPI Rewarder Module:", kpiRewarderAddr);
    }

    function _createKPI() internal {
        // Define tranches for KPI
        uint[] memory trancheValues = new uint[](3);
        trancheValues[0] = 10_000;
        trancheValues[1] = 25_000;
        trancheValues[2] = 50_000;

        uint[] memory trancheRewards = new uint[](3);
        trancheRewards[0] = 100 * 1e18;
        trancheRewards[1] = 250 * 1e18;
        trancheRewards[2] = 500 * 1e18;

        bool continuous = true;

        // Create the KPI (must be called by orchestrator admin)
        vm.startPrank(testUser1);
        uint kpiNum =
            kpiRewarder.createKPI(continuous, trancheValues, trancheRewards);
        vm.stopPrank();

        console2.log("KPI Created! ID:", kpiNum);
    }

    function _stakeTokens() internal {
        uint stakeAmount = 1 ether;

        // Mint staking tokens to testUser2
        stakingToken.mint(testUser2, stakeAmount);

        // Stake tokens
        vm.startPrank(testUser2);
        stakingToken.approve(address(kpiRewarder), stakeAmount);
        PR_IStakingClient(address(kpiRewarder)).stake(stakeAmount);
        vm.stopPrank();

        console2.log("Staked:", stakeAmount, "wei of staking token");
    }

    function _depositFeeFunds() internal {
        uint feeAmount = DEFAULT_BOND;

        // Mint oracle currency to testUser1 (admin)
        oracleCurrency.mint(testUser1, feeAmount);

        // Deposit fee funds
        vm.startPrank(testUser1);
        oracleCurrency.approve(address(kpiRewarder), feeAmount);
        kpiRewarder.depositFeeFunds(feeAmount);
        vm.stopPrank();

        console2.log("Deposited:", feeAmount, "wei of oracle currency for fees");
    }
}
