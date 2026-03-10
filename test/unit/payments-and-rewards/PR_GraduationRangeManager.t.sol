// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {
    ModuleTest,
    CP_IModule
} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";

import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IV4LiquidityOperator
} from "@pr/interfaces/PR_IV4LiquidityOperator.sol";
import {
    PR_GraduationRangeManager_Exposed
} from "@mocks/payments-and-rewards/PR_GraduationRangeManager_Exposed.sol";
import {
    PR_GraduationRangeManager_Exposed_RealSlot0
} from "@mocks/payments-and-rewards/PR_GraduationRangeManager_Exposed_RealSlot0.sol";
import {
    PoolManagerSlot0Mock
} from "@mocks/payments-and-rewards/PoolManagerSlot0Mock.sol";
import {
    PR_SlugCoverageManagerMock
} from "@mocks/payments-and-rewards/PR_SlugCoverageManagerMock.sol";
import {
    PR_V4LiquidityOperatorMock
} from "@mocks/payments-and-rewards/PR_V4LiquidityOperatorMock.sol";
import {
    PR_PositionManagerMock
} from "@mocks/payments-and-rewards/PR_PositionManagerMock.sol";

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";

/* Test PR_GraduationRangeManager
    ├── Given supportsInterface(interfaceId) is called
    │   ├── And interfaceId is PR_IGraduationRangeManager
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   └── And interfaceId is B_IDependencyReceiver
    │       └── When the function is called
    │           └── Then it should return true
    ├── Given init() is called
    │   └── When the function is called with valid orchestrator
    │       └── Then it should set orchestrator
    ├── Given checkAndHandleGraduation() is called
    │   ├── And the caller is not a module
    │   │   └── When the function is called
    │   │       └── Then it should revert NotActiveModule
    │   └── And totalTokensSold < graduationSupply
    │       └── When the function is called
    │           └── Then it should return result with graduated false
    └── ... (further Gherkin for other functions)
*/

contract PR_GraduationRangeManager_Test is ModuleTest {
    PR_GraduationRangeManager_Exposed sut;

    PR_SlugCoverageManagerMock slugCoverageManagerMock;
    PR_PositionManagerMock positionManagerMock;
    PR_V4LiquidityOperatorMock liquidityOperatorMock;

    function setUp() public {
        slugCoverageManagerMock = new PR_SlugCoverageManagerMock();
        positionManagerMock = new PR_PositionManagerMock();
        positionManagerMock.setNextTokenId(1);
        liquidityOperatorMock = new PR_V4LiquidityOperatorMock(
            IPositionManager(address(positionManagerMock))
        );
        liquidityOperatorMock.setNextTokenId(1);

        address impl = address(new PR_GraduationRangeManager_Exposed());
        sut = PR_GraduationRangeManager_Exposed(Clones.clone(impl));

        _setUpOrchestrator(sut);

        PR_IGraduationRangeManager.GraduationConfig memory gradCfg =
            PR_IGraduationRangeManager.GraduationConfig({
                targetTokenSells: 100,
                targetPrice: 0
            });
        sut.init(_orchestrator, _METADATA, abi.encode(gradCfg));

        address[] memory deps = new address[](2);
        deps[0] = address(slugCoverageManagerMock);
        deps[1] = address(liquidityOperatorMock);
        sut.supplyDependencies(deps);
    }

    function _poolKey(int24 tickSpacing_)
        internal
        pure
        returns (PoolKey memory)
    {
        return PoolKey({
            currency0: Currency.wrap(address(1)),
            currency1: Currency.wrap(address(2)),
            fee: 3000,
            tickSpacing: tickSpacing_,
            hooks: IHooks(address(0))
        });
    }

    function _graduationContext(
        address hook_,
        uint totalTokensSold_,
        address curveToken_,
        address collateralToken_,
        bool isToken0_
    )
        internal
        view
        returns (PR_IGraduationRangeManager.GraduationContext memory)
    {
        return PR_IGraduationRangeManager.GraduationContext({
            hook: hook_,
            totalTokensSold: totalTokensSold_,
            totalProceeds: 0,
            tokenConfig: PR_IGraduationRangeManager.TokenConfig({
                isToken0: isToken0_,
                collateralToken: collateralToken_,
                curveToken: curveToken_
            }),
            poolKey: _poolKey(60),
            poolManager: IPoolManager(address(0))
        });
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(address(sut.orchestrator()), address(_orchestrator));
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        sut.init(_orchestrator, _METADATA, bytes(""));
    }

    //--------------------------------------------------------------------------
    // Tests: supportsInterface

    function testPublicSupportsInterface_returnsTrueGivenPR_IGraduationRangeManager()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(type(PR_IGraduationRangeManager).interfaceId)
        );
    }

    function testPublicSupportsInterface_returnsTrueGivenB_IDependencyReceiver()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(type(B_IDependencyReceiver).interfaceId)
        );
    }

    function testPublicGetDependencyInterfaceIds_returnsSlugCoverageAndLiquidityOperatorIds()
        public
        view
    {
        bytes4[] memory ids = sut.getDependencyInterfaceIds();
        assertEq(ids.length, 2);
        assertEq(ids[0], type(PR_ISlugCoverageManager).interfaceId);
        assertEq(ids[1], type(PR_IV4LiquidityOperator).interfaceId);
    }

    //--------------------------------------------------------------------------
    // Tests: checkAndHandleGraduation

    function testExternalCheckAndHandleGraduation_revertsGivenCallerNotModule()
        public
    {
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 100, address(_token), address(_token), true
            );
        vm.prank(makeAddr("random"));
        vm.expectRevert(
            abi.encodeWithSelector(
                PR_IGraduationRangeManager.NotActiveModule.selector,
                makeAddr("random")
            )
        );
        sut.checkAndHandleGraduation(ctx);
    }

    function testExternalCheckAndHandleGraduation_returnsNotGraduatedGivenTotalTokensSoldBelowThreshold()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 40, address(_token), address(_token), true
            );
        PR_IGraduationRangeManager.GraduationCheckResult memory result =
            sut.checkAndHandleGraduation(ctx);
        assertFalse(result.graduated);
    }

    /// @dev Covers early-return path: totalTokensSold < targetTokenSells so we return result_ without calling _executeGraduationHandling.
    function testExternalCheckAndHandleGraduation_hitsEarlyReturnPathGivenZeroTokensSold()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        uint tokenIdBefore = sut.graduationRangeTokenId();
        PR_IGraduationRangeManager.GraduationCheckResult memory result =
            sut.checkAndHandleGraduation(ctx);
        assertFalse(result.graduated);
        assertEq(result.remainingReserves, 0);
        assertEq(result.remainingTokens, 0);
        assertEq(
            sut.graduationRangeTokenId(),
            tokenIdBefore,
            "no graduation range should be created"
        );
    }

    /// @dev Covers _executeGraduationHandling (graduated path): result, finishSlugs, _createGraduationRange
    function testInternalExecuteGraduationHandling_setsResultCallsFinishSlugsAndCreatesRange()
        public
    {
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(0);
        sut.setMockPoolSlot0(sqrtPriceX96, 0, 0, 0);

        address hookAddr = makeAddr("hook");
        uint hookBalance = 1000e18;
        _token.mint(hookAddr, hookBalance);
        vm.prank(hookAddr);
        _token.approve(address(sut), type(uint).max);

        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 100, address(_token), address(_token), true
            );
        ctx.totalProceeds = 200;

        PR_IGraduationRangeManager.GraduationCheckResult memory result =
            sut.exposed_executeGraduationHandling(ctx);

        assertTrue(result.graduated);
        assertEq(result.remainingReserves, 200);
        assertEq(result.remainingTokens, hookBalance);
        assertEq(slugCoverageManagerMock.lastFinishSlugsTick(), 0);
        assertEq(sut.graduationRangeTokenId(), 1);
    }

    //--------------------------------------------------------------------------
    // Tests: _createGraduationRange (exposed)

    function testInternalCreateGraduationRange_revertsGivenInsufficientBalance()
        public
    {
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(0);
        sut.setMockPoolSlot0(sqrtPriceX96, 0, 0, 0);

        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );

        vm.expectRevert("GRAD: Insufficient balance");
        sut.exposed_createGraduationRange(ctx, false);
    }

    function testInternalCreateGraduationRange_returnsTrueAndSetsRangeGivenSufficientBalancesAndToken0()
        public
    {
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(0);
        sut.setMockPoolSlot0(sqrtPriceX96, 0, 0, 0);

        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 1000e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), type(uint).max);

        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );

        bool created = sut.exposed_createGraduationRange(ctx, false);

        assertTrue(created);
        assertEq(sut.graduationRangeTokenId(), 1);
        assertTrue(sut.graduationRangeLower() < 0);
        assertTrue(sut.graduationRangeUpper() > 0);
    }

    function testInternalCreateGraduationRange_returnsTrueAndSetsRangeGivenSufficientBalancesAndToken1()
        public
    {
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(0);
        sut.setMockPoolSlot0(sqrtPriceX96, 0, 0, 0);

        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 1000e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), type(uint).max);

        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), false
            );

        bool created = sut.exposed_createGraduationRange(ctx, false);

        assertTrue(created);
        assertEq(sut.graduationRangeTokenId(), 1);
        assertTrue(sut.graduationRangeLower() < 0);
        assertTrue(sut.graduationRangeUpper() > 0);
    }

    function testInternalCreateGraduationRange_returnsFalseWhenCurveTransferFails()
        public
    {
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(0);
        sut.setMockPoolSlot0(sqrtPriceX96, 0, 0, 0);

        address hookAddr = makeAddr("hook");
        // Split so total is enough for liquidity but each of (operator, hook) < usedCurveTokens
        _token.mint(address(liquidityOperatorMock), 50e18);
        _token.mint(hookAddr, 50e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), type(uint).max);

        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );

        bool created = sut.exposed_createGraduationRange(ctx, false);

        assertFalse(created, "created");
        assertEq(sut.graduationRangeTokenId(), 0, "graduationRangeTokenId");
    }

    function testInternalCreateGraduationRange_returnsFalseWhenCollateralTransferFails()
        public
    {
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(0);
        sut.setMockPoolSlot0(sqrtPriceX96, 0, 0, 0);

        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 1000e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), type(uint).max);

        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );

        sut.setForceCollateralTransferFail(true);
        bool created = sut.exposed_createGraduationRange(ctx, false);

        assertFalse(created, "created");
        assertEq(sut.graduationRangeTokenId(), 0, "graduationRangeTokenId");
    }

    //--------------------------------------------------------------------------
    // Tests: _getPoolSlot0 (production path via mock PoolManager extsload)

    function testInternalGetPoolSlot0_readsSlot0FromMockPoolManager() public {
        PoolManagerSlot0Mock mock = new PoolManagerSlot0Mock();
        PoolKey memory key = _poolKey(60);
        PoolId poolId = PoolIdLibrary.toId(key);

        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(100);
        int24 tick = 100;
        uint24 protocolFee = 500;
        uint24 lpFee = 3000;
        mock.setSlot0ForPool(poolId, sqrtPriceX96, tick, protocolFee, lpFee);

        PR_GraduationRangeManager_Exposed_RealSlot0 realSlot0 =
            new PR_GraduationRangeManager_Exposed_RealSlot0();
        (
            uint160 gotSqrt,
            int24 gotTick,
            uint24 gotProtocolFee,
            uint24 gotLpFee
        ) = realSlot0.exposed_getPoolSlot0(IPoolManager(address(mock)), poolId);

        assertEq(gotSqrt, sqrtPriceX96, "sqrtPriceX96");
        assertEq(gotTick, tick, "tick");
        assertEq(gotProtocolFee, protocolFee, "protocolFee");
        assertEq(gotLpFee, lpFee, "lpFee");
    }

    //--------------------------------------------------------------------------
    // Tests: View getters

    function testPublicGraduationRangeTokenId_returnsZeroGivenNoGraduation()
        public
        view
    {
        assertEq(sut.graduationRangeTokenId(), 0);
    }

    function testPublicGraduationRangeLower_returnsZeroGivenNoGraduation()
        public
        view
    {
        assertEq(sut.graduationRangeLower(), 0);
    }

    function testPublicGraduationRangeUpper_returnsZeroGivenNoGraduation()
        public
        view
    {
        assertEq(sut.graduationRangeUpper(), 0);
    }

    //--------------------------------------------------------------------------
    // Tests: _alignTickToSpacing (exposed)

    function testInternalAlignTickToSpacing_returnsTickUnchangedGivenTickSpacingZero()
        public
        view
    {
        assertEq(sut.exposed_alignTickToSpacing(100, _poolKey(0)), 100);
    }

    function testInternalAlignTickToSpacing_alignsGivenTickSpacing60()
        public
        view
    {
        assertEq(sut.exposed_alignTickToSpacing(100, _poolKey(60)), 60);
        assertEq(sut.exposed_alignTickToSpacing(-100, _poolKey(60)), -120);
    }

    //--------------------------------------------------------------------------
    // Tests: _getAmount0ForLiquidityFromSqrtPrices / _getAmount1ForLiquidityFromSqrtPrices (exposed)

    function testInternalGetAmount0ForLiquidityFromSqrtPrices_returnsAmountGivenValidPrices()
        public
        view
    {
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        uint amount0 = sut.exposed_getAmount0ForLiquidityFromSqrtPrices(
            sqrtA, sqrtB, 1000
        );
        assertTrue(amount0 > 0);
    }

    function testInternalGetAmount1ForLiquidityFromSqrtPrices_returnsAmountGivenValidPrices()
        public
        view
    {
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        uint amount1 = sut.exposed_getAmount1ForLiquidityFromSqrtPrices(
            sqrtA, sqrtB, 1000
        );
        assertTrue(amount1 > 0);
    }

    /// @dev Covers swapped-prices branch (sqrtPriceAX96_ > sqrtPriceBX96_) in _getAmount0ForLiquidityFromSqrtPrices
    function testInternalGetAmount0ForLiquidityFromSqrtPrices_returnsSameResultGivenSwappedPrices()
        public
        view
    {
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        uint amount0Ordered = sut.exposed_getAmount0ForLiquidityFromSqrtPrices(
            sqrtA, sqrtB, 1000
        );
        uint amount0Swapped = sut.exposed_getAmount0ForLiquidityFromSqrtPrices(
            sqrtB, sqrtA, 1000
        );
        assertEq(amount0Ordered, amount0Swapped);
    }

    /// @dev Covers swapped-prices branch (sqrtPriceAX96_ > sqrtPriceBX96_) in _getAmount1ForLiquidityFromSqrtPrices
    function testInternalGetAmount1ForLiquidityFromSqrtPrices_returnsSameResultGivenSwappedPrices()
        public
        view
    {
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        uint amount1Ordered = sut.exposed_getAmount1ForLiquidityFromSqrtPrices(
            sqrtA, sqrtB, 1000
        );
        uint amount1Swapped = sut.exposed_getAmount1ForLiquidityFromSqrtPrices(
            sqrtB, sqrtA, 1000
        );
        assertEq(amount1Ordered, amount1Swapped);
    }

    //--------------------------------------------------------------------------
    // Tests: _getAmountsForLiquidity (exposed) - reverts when price outside range

    function testInternalGetAmountsForLiquidity_revertsGivenPriceBelowRange()
        public
    {
        uint160 sqrtPrice = TickMath.getSqrtPriceAtTick(-200);
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        vm.expectRevert(
            PR_IGraduationRangeManager.PriceOutsideGraduationRange.selector
        );
        sut.exposed_getAmountsForLiquidity(sqrtPrice, sqrtA, sqrtB, 1000);
    }

    function testInternalGetAmountsForLiquidity_revertsGivenPriceAboveRange()
        public
    {
        uint160 sqrtPrice = TickMath.getSqrtPriceAtTick(200);
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        vm.expectRevert(
            PR_IGraduationRangeManager.PriceOutsideGraduationRange.selector
        );
        sut.exposed_getAmountsForLiquidity(sqrtPrice, sqrtA, sqrtB, 1000);
    }

    /// @dev Covers _getAmountsForLiquidity swapped order branch (sqrtPriceAX96 > sqrtPriceBX96)
    function testInternalGetAmountsForLiquidity_returnsAmountsGivenSwappedOrderOfSqrtPrices()
        public
        view
    {
        uint160 sqrtPrice = TickMath.getSqrtPriceAtTick(0);
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(-100);
        (uint amount0, uint amount1) =
            sut.exposed_getAmountsForLiquidity(sqrtPrice, sqrtA, sqrtB, 1000);
        assertTrue(amount0 > 0);
        assertTrue(amount1 > 0);
    }

    //--------------------------------------------------------------------------
    // Tests: _getTotalBalances (exposed)

    function testInternalGetTotalBalances_returnsZeroGivenNoBalances() public {
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        (uint curve, uint collateral) = sut.exposed_getTotalBalances(ctx);
        assertEq(curve, 0);
        assertEq(collateral, 0);
    }

    function testInternalGetTotalBalances_returnsSumGivenBalancesInHookAndOperator()
        public
    {
        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 100e18);
        _token.mint(address(liquidityOperatorMock), 50e18);
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        (uint curve, uint collateral) = sut.exposed_getTotalBalances(ctx);
        assertEq(curve, 150e18);
        assertEq(collateral, 150e18);
    }

    //--------------------------------------------------------------------------
    // Tests: _transferCurveTokensForSlug / _transferCollateralTokensForSlug (exposed)

    function testInternalTransferCurveTokensForSlug_returnsTrueGivenCurveTokenZero()
        public
    {
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(0), address(_token), true
            );
        assertTrue(sut.exposed_transferCurveTokensForSlug(ctx, 100));
    }

    function testInternalTransferCollateralTokensForSlug_returnsTrueGivenCollateralTokenZero()
        public
    {
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(0), true
            );
        assertTrue(sut.exposed_transferCollateralTokensForSlug(ctx, 100));
    }

    //--------------------------------------------------------------------------
    // Tests: _calculateGraduationLiquidity (exposed)

    function testInternalCalculateGraduationLiquidity_returnsLiquidityGivenBalancesAndPrices()
        public
        view
    {
        PR_IGraduationRangeManager.GraduationTicksAndPrices memory
            ticksAndPrices;
        ticksAndPrices.rangeLower = -60;
        ticksAndPrices.rangeUpper = 60;
        ticksAndPrices.sqrtPriceLowerX96 = TickMath.getSqrtPriceAtTick(-60);
        ticksAndPrices.sqrtPriceUpperX96 = TickMath.getSqrtPriceAtTick(60);
        ticksAndPrices.sqrtPriceAtGraduationX96 = TickMath.getSqrtPriceAtTick(0);
        PR_IGraduationRangeManager.GraduationLiquidityValues memory result =
            sut.exposed_calculateGraduationLiquidity(
                ticksAndPrices, 1e18, 1e18, true
            );
        assertTrue(result.liquidity > 0);
        assertTrue(result.usedCurveTokens > 0);
        assertTrue(result.usedCollateral > 0);
    }

    function testInternalGetAmountsForLiquidity_returnsAmountsGivenPriceInsideRange()
        public
        view
    {
        uint160 sqrtPrice = TickMath.getSqrtPriceAtTick(0);
        uint160 sqrtA = TickMath.getSqrtPriceAtTick(-100);
        uint160 sqrtB = TickMath.getSqrtPriceAtTick(100);
        (uint amount0, uint amount1) =
            sut.exposed_getAmountsForLiquidity(sqrtPrice, sqrtA, sqrtB, 1000);
        assertTrue(amount0 > 0);
        assertTrue(amount1 > 0);
    }

    //--------------------------------------------------------------------------
    // Tests: _transferCurveTokensForSlug / _transferCollateralTokensForSlug with ERC20

    function testInternalTransferCurveTokensForSlug_returnsTrueAndTransfersGivenHookHasBalance()
        public
    {
        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 100);
        vm.prank(hookAddr);
        _token.approve(address(sut), 100);
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        assertTrue(sut.exposed_transferCurveTokensForSlug(ctx, 100));
        assertEq(_token.balanceOf(address(liquidityOperatorMock)), 100);
    }

    /// @dev Covers early return when liquidityOperator balance >= curveTokenAmount_ (458-459)
    function testInternalTransferCurveTokensForSlug_returnsTrueGivenOperatorHasEnoughBalance()
        public
    {
        _token.mint(address(liquidityOperatorMock), 200);
        address hookAddr = makeAddr("hook");
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        assertTrue(sut.exposed_transferCurveTokensForSlug(ctx, 100));
        assertEq(_token.balanceOf(address(liquidityOperatorMock)), 200);
    }

    function testInternalTransferCollateralTokensForSlug_returnsTrueAndTransfersGivenHookHasBalance()
        public
    {
        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 100);
        vm.prank(hookAddr);
        _token.approve(address(sut), 100);
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        assertTrue(sut.exposed_transferCollateralTokensForSlug(ctx, 100));
        assertEq(_token.balanceOf(address(liquidityOperatorMock)), 100);
    }

    function testInternalTransferCurveTokensForSlug_returnsFalseGivenHookBalanceLessThanAmount()
        public
    {
        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 50);
        vm.prank(hookAddr);
        _token.approve(address(sut), 100);
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        assertFalse(sut.exposed_transferCurveTokensForSlug(ctx, 100));
    }

    function testInternalTransferCollateralTokensForSlug_returnsFalseGivenHookBalanceLessThanAmount()
        public
    {
        address hookAddr = makeAddr("hook");
        _token.mint(hookAddr, 50);
        vm.prank(hookAddr);
        _token.approve(address(sut), 100);
        PR_IGraduationRangeManager.GraduationContext memory ctx =
            _graduationContext(
                hookAddr, 0, address(_token), address(_token), true
            );
        assertFalse(sut.exposed_transferCollateralTokensForSlug(ctx, 100));
    }
}
