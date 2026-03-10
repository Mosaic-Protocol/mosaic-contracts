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

// Interfaces
import {WF_IHookClmm} from "@wf/interfaces/WF_IHookClmm.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
// Contracts
import {WF_HookClmm} from "@wf/WF_HookClmm.sol";
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";

// External
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {
    IPositionManager
} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Mocks / Test Utils
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";
import {
    PR_PositionManagerMock
} from "test/mocks/payments-and-rewards/PR_PositionManagerMock.sol";

/**
 * @title Hook CLMM Workflow Factory E2E Test
 *
 * @notice End-to-end test for creating Hook CLMM workflows via the WF_HookClmm factory.
 *         This test covers:
 *         1. Deploying the Hook CLMM Factory orchestrator
 *         2. Creating a Hook CLMM workflow instance via the factory
 *         3. Verifying the created orchestrator has the expected modules (VM_Hook_CLMM, etc.)
 *         4. Verifying basic config and state of the created Hook CLMM module
 *
 * @dev    Uses minimal placeholders for PoolManager and PositionManager since the factory
 *         and VM_Hook_CLMM init only store addresses; no external calls are made during
 *         workflow creation.
 *
 * @author Mosaic
 */
contract WF_HookClmmE2E is E2ETest {
    // Module Configurations for the factory orchestrator
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    // Test addresses
    address testCreator = address(0xA11CE);

    // Tokens
    ERC20Mock curveToken;
    ERC20Mock collateralToken;

    // Placeholders for Uniswap V4 contracts (no calls made during factory flow)
    PoolManagerPlaceholder poolManagerPlaceholder;
    PR_PositionManagerMock positionManagerMock;

    // Factory orchestrator
    CP_IWorkflowCoordinator factoryOrchestrator;

    // Created Hook CLMM workflow
    CP_IWorkflowCoordinator hookClmmOrchestrator;
    VM_Hook_CLMM clmmHook;

    function setUp() public override {
        // Setup common E2E framework
        super.setUp();

        // Deploy tokens
        curveToken = new ERC20Mock("Curve Token", "CRV");
        collateralToken = new ERC20Mock("Collateral", "COL");

        // Deploy placeholders (VM_Hook_CLMM init only stores addresses; no calls during creation)
        poolManagerPlaceholder = new PoolManagerPlaceholder();
        positionManagerMock = new PR_PositionManagerMock();

        // Set Up modules for the factory orchestrator
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault,
                abi.encode(address(collateralToken))
            )
        );

        setUpRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Roles, abi.encode(testCreator)
            )
        );

        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, abi.encode("")
            )
        );

        setUpVM_Hook_CLMM();
        setUpPR_V4LiquidityOperator();
        setUpPR_SlugCoverageManager();
        setUpPR_SlugCurveAmountCalculator_Quadratic();
        setUpPR_SlugLiquidityParametersCalculator();
        setUpPR_GraduationRangeManager();
        setUpWF_HookClmm();

        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_WF_HookClmm,
                abi.encode(address(orchestratorFactory))
            )
        );

        // Create the factory orchestrator
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false,
                independentUpdateAdmin: address(0)
            });

        factoryOrchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        console2.log("Factory Orchestrator:", address(factoryOrchestrator));
    }

    // ==========================================================================
    // Test Cases
    // ==========================================================================

    function test_e2e_HookClmmFactoryCreation() public view {
        // Verify factoryOrchestrator has the expected modules (FundingManager, Authorizer, PaymentProcessor, WF_HookClmm)
        address[] memory modules = factoryOrchestrator.listModules();
        assertEq(
            modules.length,
            4,
            "Factory orchestrator should have 4 modules"
        );

        // Verify the Hook CLMM Factory module is present
        address factoryModule = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IHookClmm).interfaceId
        );
        assertTrue(
            factoryModule != address(0), "Hook CLMM Factory module not found"
        );
    }

    function test_e2e_CreateHookClmmWorkflow() public {
        _createHookClmmWorkflow();

        // Verify the Hook CLMM workflow was created
        assertTrue(
            address(hookClmmOrchestrator) != address(0),
            "Hook CLMM Orchestrator should be created"
        );
        assertTrue(
            address(clmmHook) != address(0),
            "VM_Hook_CLMM module should be found"
        );

        // Verify funding manager is the Hook CLMM
        assertEq(
            address(hookClmmOrchestrator.fundingManager()),
            address(clmmHook),
            "Funding manager should be VM_Hook_CLMM"
        );
    }

    function test_e2e_CreatedWorkflowHasCorrectConfig() public {
        _createHookClmmWorkflow();

        // Verify token config
        VM_IHook_CLMM.TokenConfig memory tokenCfg =
            clmmHook.getTokenConfig();
        assertEq(
            tokenCfg.curveToken,
            address(curveToken),
            "Curve token should match"
        );
        assertEq(
            tokenCfg.collateralToken,
            address(collateralToken),
            "Collateral token should match"
        );
        assertEq(
            address(clmmHook.token()),
            address(curveToken),
            "token() should return curve token"
        );

        // Verify supply config (now split between coverage manager and graduation manager)
        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            clmmHook.slugCoverageManager().rebalancingConfig();
        uint maxSupply = rebalCfg.maxSupply;
        uint targetTokenSells =
            clmmHook.graduationRangeManager().graduationConfig().targetTokenSells;
        assertGt(maxSupply, 0, "maxSupply should be > 0");
        assertGt(targetTokenSells, 0, "targetTokenSells should be > 0");
        assertLe(
            targetTokenSells, maxSupply, "targetTokenSells should be <= maxSupply"
        );

        // Verify pool manager address stored
        assertEq(
            address(clmmHook.poolManager()),
            address(poolManagerPlaceholder),
            "Pool manager address should match"
        );

        // Verify slug coverage manager dependency is set (required for VM_Hook_CLMM)
        assertTrue(
            address(clmmHook.slugCoverageManager()) != address(0),
            "Slug coverage manager should be set"
        );
    }

    function test_e2e_CreatedWorkflowHasExpectedModules() public {
        _createHookClmmWorkflow();

        // Verify the orchestrator has the expected module count
        // FundingManager (VM_Hook_CLMM) + Authorizer + PaymentProcessor + 5 optional
        address[] memory modules = hookClmmOrchestrator.listModules();
        assertEq(
            modules.length,
            8,
            "Hook CLMM orchestrator should have 8 modules"
        );

        // Verify VM_Hook_CLMM is the funding manager
        assertEq(
            address(hookClmmOrchestrator.fundingManager()),
            address(clmmHook),
            "VM_Hook_CLMM should be funding manager"
        );
    }

    function test_e2e_FullFactoryWorkflow() public {
        // Verify factory exists
        address factoryAddr = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IHookClmm).interfaceId
        );
        assertTrue(factoryAddr != address(0), "Factory should exist");

        // Create workflow
        _createHookClmmWorkflow();

        // Verify orchestrator id
        uint orchestratorId = hookClmmOrchestrator.orchestratorId();
        assertGt(orchestratorId, 0, "Orchestrator ID should be > 0");

        // Verify initial state
        VM_IHook_CLMM.BondingCurveState memory state = clmmHook.getState();
        assertEq(state.totalTokensSold, 0, "Initial totalTokensSold should be 0");
        assertEq(state.totalProceeds, 0, "Initial totalProceeds should be 0");
        assertFalse(clmmHook.hasGraduated(), "Should not have graduated initially");

        console2.log("===========================================");
        console2.log("Full Hook CLMM Factory Workflow E2E Test Complete!");
        console2.log("===========================================");
    }

    function test_e2e_RevertWhenInvalidConfigAddress() public {
        address factoryAddr = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IHookClmm).interfaceId
        );
        WF_IHookClmm factory = WF_IHookClmm(factoryAddr);

        WF_IHookClmm.HookClmmWorkflowConfig memory invalidConfig =
            _buildValidConfig();
        invalidConfig.curveToken = IERC20(address(0));

        vm.expectRevert(WF_IHookClmm.WF_HookClmm__InvalidConfigAddress.selector);
        factory.createHookClmmWorkflow(invalidConfig);
    }

    function test_e2e_RevertWhenInvalidSupplyConfig() public {
        address factoryAddr = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IHookClmm).interfaceId
        );
        WF_IHookClmm factory = WF_IHookClmm(factoryAddr);

        WF_IHookClmm.HookClmmWorkflowConfig memory invalidConfig =
            _buildValidConfig();
        invalidConfig.rebalancingConfig.maxSupply = 0;

        vm.expectRevert(WF_IHookClmm.WF_HookClmm__InvalidSupplyConfig.selector);
        factory.createHookClmmWorkflow(invalidConfig);
    }

    function test_e2e_RevertWhenInvalidTickGeometryConfig() public {
        address factoryAddr = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IHookClmm).interfaceId
        );
        WF_IHookClmm factory = WF_IHookClmm(factoryAddr);

        WF_IHookClmm.HookClmmWorkflowConfig memory invalidConfig =
            _buildValidConfig();
        invalidConfig.tickGeometryConfig.gamma = 0;

        vm.expectRevert(
            WF_IHookClmm.WF_HookClmm__InvalidTickGeometryConfig.selector
        );
        factory.createHookClmmWorkflow(invalidConfig);
    }

    // ==========================================================================
    // Internal Helper Functions
    // ==========================================================================

    function _createHookClmmWorkflow() internal {
        address factoryAddr = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IHookClmm).interfaceId
        );
        WF_IHookClmm factory = WF_IHookClmm(factoryAddr);

        WF_IHookClmm.HookClmmWorkflowConfig memory config = _buildValidConfig();

        vm.startPrank(testCreator);
        address orchestratorAddr = factory.createHookClmmWorkflow(config);
        vm.stopPrank();

        hookClmmOrchestrator = CP_IWorkflowCoordinator(orchestratorAddr);
        clmmHook = VM_Hook_CLMM(
            payable(address(hookClmmOrchestrator.fundingManager()))
        );

        // Supply dependencies for the created orchestrator
        _supplyDependencies(orchestratorAddr, testCreator);

        console2.log("Hook CLMM Orchestrator:", orchestratorAddr);
        console2.log("VM_Hook_CLMM Module:", address(clmmHook));
    }

    function _buildValidConfig()
        internal
        view
        returns (WF_IHookClmm.HookClmmWorkflowConfig memory)
    {
        WF_IHookClmm hookClmmFactory = WF_IHookClmm(
            L_DependencyReceiver.findModuleByInterface(
                factoryOrchestrator, type(WF_IHookClmm).interfaceId
            )
        );
        uint maxSupply = 1_000_000 * 1e18;
        VM_IHook_CLMM.TickGeometryConfig memory tickGeomCfg =
            VM_IHook_CLMM.TickGeometryConfig({startingTick: 0, gamma: 6000});
        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            PR_ISlugCoverageManager.RebalancingConfig({
                slugRangeWidth: 120,
                slugsAhead: 30,
                maxSupply: maxSupply
            });
        bool isToken0 = address(curveToken) < address(collateralToken);
        uint24 protocolFeeBps = 200;
        // Target token sells: same ratio as DeployUniswapV4Hook (95% of maxSupply).
        uint targetTokenSells = (95 * maxSupply) / 100;

        return WF_IHookClmm.HookClmmWorkflowConfig({
            curveToken: curveToken,
            poolManager: IPoolManager(address(poolManagerPlaceholder)),
            tickGeometryConfig: tickGeomCfg,
            feeConfig: VM_IHook_CLMM.FeeConfig({
                protocolFeeBps: protocolFeeBps,
                treasury: treasury
            }),
            tokenConfig: VM_IHook_CLMM.TokenConfig({
                isToken0: isToken0,
                curveToken: address(curveToken),
                collateralToken: address(collateralToken)
            }),
            creator: testCreator,
            positionManager: IPositionManager(address(positionManagerMock)),
            rebalancingConfig: rebalCfg,
            graduationConfig: PR_IGraduationRangeManager.GraduationConfig({
                targetTokenSells: targetTokenSells,
                targetPrice: 0
            })
        });
    }
}

/**
 * @title PoolManagerPlaceholder
 * @dev Minimal placeholder for IPoolManager. VM_Hook_CLMM only stores the address during init;
 *      no external calls are made to PoolManager during orchestrator creation.
 */
contract PoolManagerPlaceholder {}
