// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";

import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IV4LiquidityOperator
} from "@pr/interfaces/PR_IV4LiquidityOperator.sol";
import {
    PR_ISlugCurveAmountCalculator
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator.sol";
import {
    PR_ISlugLiquidityParametersCalculator
} from "@pr/interfaces/PR_ISlugLiquidityParametersCalculator.sol";
import {
    PR_SlugCoverageManager_Exposed
} from "@mocks/payments-and-rewards/PR_SlugCoverageManager_Exposed.sol";
import {
    PR_SlugCoverageManager_RealGetCurrentTick
} from "@mocks/payments-and-rewards/PR_SlugCoverageManager_RealGetCurrentTick.sol";
import {
    PoolManagerSlot0Mock
} from "@mocks/payments-and-rewards/PoolManagerSlot0Mock.sol";
import {
    PR_V4LiquidityOperatorMock
} from "@mocks/payments-and-rewards/PR_V4LiquidityOperatorMock.sol";
import {
    PR_PositionManagerMock
} from "@mocks/payments-and-rewards/PR_PositionManagerMock.sol";
import {
    PR_SlugCurveAmountCalculatorMock
} from "@mocks/payments-and-rewards/PR_SlugCurveAmountCalculatorMock.sol";
import {
    PR_SlugLiquidityParametersCalculatorMock
} from "@mocks/payments-and-rewards/PR_SlugLiquidityParametersCalculatorMock.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";

/* Test PR_SlugCoverageManager
    ├── Given supportsInterface(interfaceId) is called
    │   ├── And interfaceId is PR_ISlugCoverageManager
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   ├── And interfaceId is B_IDependencyReceiver
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   └── And interfaceId is other
    │       └── When the function is called
    │           └── Then it should return false or delegate to super
    ├── Given init() is called
    │   └── When the function is called with valid orchestrator and config
    │       └── Then it should set rebalancingConfig from configData_
    ├── Given setPoolKeyAndHook() is called
    │   ├── And isFinished is true
    │   │   └── When the function is called
    │   │       └── Then it should revert SlugsAlreadyFinished
    │   ├── And poolKey.hooks is already set (non-zero)
    │   │   └── When the function is called
    │   │       └── Then it should revert PoolKeyAlreadySet
    │   ├── And hook_ is address(0)
    │   │   └── When the function is called
    │   │       └── Then it should revert InvalidHookAddress
    │   └── And poolKey not set and hook valid
    │       └── When the function is called
    │           └── Then it should set poolKey and hook
    └── ... (further Gherkin for other functions)
*/

contract PR_SlugCoverageManager_Test is ModuleTest {
    using PoolIdLibrary for PoolKey;

    PR_SlugCoverageManager_Exposed sut;

    PR_PositionManagerMock positionManagerMock;
    PR_V4LiquidityOperatorMock liquidityOperatorMock;
    PR_SlugCurveAmountCalculatorMock curveCalculatorMock;
    PR_SlugLiquidityParametersCalculatorMock liquidityParamsMock;

    function setUp() public {
        positionManagerMock = new PR_PositionManagerMock();
        positionManagerMock.setNextTokenId(1);

        liquidityOperatorMock = new PR_V4LiquidityOperatorMock(
            IPositionManager(address(positionManagerMock))
        );
        liquidityOperatorMock.setNextTokenId(1);

        curveCalculatorMock = new PR_SlugCurveAmountCalculatorMock();
        liquidityParamsMock = new PR_SlugLiquidityParametersCalculatorMock();

        address impl = address(new PR_SlugCoverageManager_Exposed());
        sut = PR_SlugCoverageManager_Exposed(Clones.clone(impl));

        _setUpOrchestrator(sut);

        PR_ISlugCoverageManager.RebalancingConfig memory rebalancingConfig =
            PR_ISlugCoverageManager.RebalancingConfig({
                slugRangeWidth: 120,
                slugsAhead: 5,
                maxSupply: 1e24
            });
        sut.init(_orchestrator, _METADATA, abi.encode(rebalancingConfig));

        address[] memory deps = new address[](3);
        deps[0] = address(liquidityOperatorMock);
        deps[1] = address(curveCalculatorMock);
        deps[2] = address(liquidityParamsMock);
        sut.supplyDependencies(deps);
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(address(sut.orchestrator()), address(_orchestrator));
        PR_ISlugCoverageManager.RebalancingConfig memory cfg =
            sut.rebalancingConfig();
        assertEq(cfg.slugRangeWidth, 120);
        assertEq(cfg.slugsAhead, 5);
        assertEq(cfg.maxSupply, 1e24);
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        PR_ISlugCoverageManager.RebalancingConfig memory rebalancingConfig =
            PR_ISlugCoverageManager.RebalancingConfig({
                slugRangeWidth: 120,
                slugsAhead: 5,
                maxSupply: 1e24
            });
        sut.init(_orchestrator, _METADATA, abi.encode(rebalancingConfig));
    }

    //--------------------------------------------------------------------------
    // Tests: supportsInterface

    function testPublicSupportsInterface_returnsTrueGivenPR_ISlugCoverageManager()
        public
    {
        assertTrue(
            sut.supportsInterface(type(PR_ISlugCoverageManager).interfaceId)
        );
    }

    function testPublicSupportsInterface_returnsTrueGivenB_IDependencyReceiver()
        public
    {
        assertTrue(
            sut.supportsInterface(type(B_IDependencyReceiver).interfaceId)
        );
    }

    function testPublicGetDependencyInterfaceIds_returnsLiquidityOperatorAndCalculatorsIds()
        public
        view
    {
        bytes4[] memory ids = sut.getDependencyInterfaceIds();
        assertEq(ids.length, 3);
        assertEq(ids[0], type(PR_IV4LiquidityOperator).interfaceId);
        assertEq(ids[1], type(PR_ISlugCurveAmountCalculator).interfaceId);
        assertEq(
            ids[2], type(PR_ISlugLiquidityParametersCalculator).interfaceId
        );
    }

    //--------------------------------------------------------------------------
    // Tests: setPoolKeyAndHook

    function _poolKey(int24 tickSpacing_, address hooks_)
        internal
        pure
        returns (PoolKey memory)
    {
        return PoolKey({
            currency0: Currency.wrap(address(1)),
            currency1: Currency.wrap(address(2)),
            fee: 3000,
            tickSpacing: tickSpacing_,
            hooks: IHooks(hooks_)
        });
    }

    /* Test setPoolKeyAndHook() function
        ├── Given isFinished is true
        │   └── When setPoolKeyAndHook is called
        │       └── Then it should revert SlugsAlreadyFinished
        ├── Given poolKey.hooks is already set (non-zero)
        │   └── When setPoolKeyAndHook is called
        │       └── Then it should revert PoolKeyAlreadySet
        ├── Given hook_ is address(0)
        │   └── When setPoolKeyAndHook is called
        │       └── Then it should revert InvalidHookAddress
        └── Given poolKey not set and hook valid
            └── When setPoolKeyAndHook is called
                └── Then it should set poolKey and hook
    */

    function testExternalSetPoolKeyAndHook_revertsGivenHookAddressZero()
        public
    {
        vm.expectRevert(PR_ISlugCoverageManager.InvalidHookAddress.selector);
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), address(0));
    }

    function testExternalSetPoolKeyAndHook_succeedsGivenValidPoolKeyAndHook()
        public
    {
        address hookAddr = makeAddr("hook");
        PoolKey memory pk = _poolKey(60, address(0));
        sut.setPoolKeyAndHook(pk, hookAddr);
        assertEq(sut.hook(), hookAddr);
        (,,, int24 tickSpacing,) = sut.poolKey();
        assertEq(tickSpacing, 60);
    }

    function testExternalSetPoolKeyAndHook_revertsGivenPoolKeyAlreadySet()
        public
    {
        address hookAddr = makeAddr("hook");
        address hooksAddr = makeAddr("hooks");
        PoolKey memory pk = _poolKey(60, hooksAddr);
        sut.setPoolKeyAndHook(pk, hookAddr);
        vm.expectRevert(PR_ISlugCoverageManager.PoolKeyAlreadySet.selector);
        sut.setPoolKeyAndHook(_poolKey(120, hooksAddr), hookAddr);
    }

    function testInternalMintPositionInternal_returnsZeroGivenTickSpacingZero()
        public
    {
        sut.setPoolKeyAndHook(_poolKey(0, address(0)), makeAddr("hook"));
        PR_ISlugCoverageManager.SlugParams memory params =
            PR_ISlugCoverageManager.SlugParams({
                curveTokenAmount: 0,
                collateralTokenAmount: 0,
                calculatedLiquidity: 0
            });
        uint tokenId = sut.exposed_mintPositionInternal(0, 60, params, false);
        assertEq(tokenId, 0);
    }

    function testInternalMintPositionInternal_returnsTokenIdFromMintWhenPoolInitialized()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        PR_ISlugCoverageManager.SlugParams memory params =
            PR_ISlugCoverageManager.SlugParams({
                curveTokenAmount: 1e18,
                collateralTokenAmount: 0,
                calculatedLiquidity: 1e18
            });
        uint tokenId = sut.exposed_mintPositionInternal(0, 60, params, false);
        assertEq(tokenId, 1);
    }

    //--------------------------------------------------------------------------
    // Tests: _onlyNotFinished (exposed)

    /* Test _onlyNotFinished() internal
        ├── Given isFinished is false
        │   └── When exposed_onlyNotFinished is called
        │       └── Then it should not revert
        └── Given isFinished is true
            └── When exposed_onlyNotFinished is called
                └── Then it should revert SlugsAlreadyFinished
    */

    function testInternalOnlyNotFinished_revertsGivenSlugsAlreadyFinished()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        sut.finishSlugs(0);
        vm.expectRevert(PR_ISlugCoverageManager.SlugsAlreadyFinished.selector);
        sut.exposed_onlyNotFinished();
    }

    //--------------------------------------------------------------------------
    // Tests: _alignTickToSpacing (exposed, pure)

    /* Test _alignTickToSpacing() internal pure
        ├── Given tickSpacing is 0 (pool not initialized)
        │   └── When _alignTickToSpacing is called
        │       └── Then it should return tick unchanged
        ├── Given tick is negative
        │   └── When _alignTickToSpacing is called
        │       └── Then it should round down towards more negative
        └── Given tick is positive
            └── When _alignTickToSpacing is called
                └── Then it should round down towards zero
    */

    function testInternalAlignTickToSpacing_returnsTickUnchangedGivenTickSpacingZero()
        public
        view
    {
        PoolKey memory pk = _poolKey(0, address(0));
        int24 aligned = sut.exposed_alignTickToSpacing(100, pk);
        assertEq(aligned, 100);
    }

    function testInternalAlignTickToSpacing_alignsPositiveTickGivenTickSpacing60()
        public
        view
    {
        PoolKey memory pk = _poolKey(60, address(0));
        assertEq(sut.exposed_alignTickToSpacing(100, pk), 60);
        assertEq(sut.exposed_alignTickToSpacing(60, pk), 60);
        assertEq(sut.exposed_alignTickToSpacing(119, pk), 60);
    }

    function testInternalAlignTickToSpacing_alignsNegativeTickGivenTickSpacing60()
        public
        view
    {
        PoolKey memory pk = _poolKey(60, address(0));
        assertEq(sut.exposed_alignTickToSpacing(-100, pk), -120);
        assertEq(sut.exposed_alignTickToSpacing(-60, pk), -60);
    }

    //--------------------------------------------------------------------------
    // Tests: _getCurrentTick (real implementation via PR_SlugCoverageManager_RealGetCurrentTick)

    /// @dev Covers _getCurrentTick real body: tickSpacing == 0 returns 0
    function testInternalGetCurrentTick_returnsZeroGivenTickSpacingZero()
        public
    {
        PR_SlugCoverageManager_RealGetCurrentTick realSut =
            _deployAndInitRealGetCurrentTick();
        realSut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        PoolKey memory pkZeroSpacing = _poolKey(0, address(0));
        int24 tick = realSut.exposed_getCurrentTick(
            pkZeroSpacing, IPoolManager(makeAddr("pm"))
        );
        assertEq(tick, 0);
    }

    /// @dev Covers _getCurrentTick real body: hook == address(0) returns 0
    function testInternalGetCurrentTick_returnsZeroGivenHookZero() public {
        PR_SlugCoverageManager_RealGetCurrentTick realSut =
            _deployAndInitRealGetCurrentTick();
        PoolKey memory pk = _poolKey(60, address(0));
        PoolManagerSlot0Mock mockPm = new PoolManagerSlot0Mock();
        mockPm.setSlot0ForPool(pk.toId(), uint160(1e18), 100, 0, 0);
        int24 tick =
            realSut.exposed_getCurrentTick(pk, IPoolManager(address(mockPm)));
        assertEq(tick, 0);
    }

    /// @dev Covers _getCurrentTick real body: poolManager == address(0) returns 0
    function testInternalGetCurrentTick_returnsZeroGivenPoolManagerZero()
        public
    {
        PR_SlugCoverageManager_RealGetCurrentTick realSut =
            _deployAndInitRealGetCurrentTick();
        realSut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        PoolKey memory pk = _poolKey(60, address(0));
        int24 tick =
            realSut.exposed_getCurrentTick(pk, IPoolManager(address(0)));
        assertEq(tick, 0);
    }

    /// @dev Covers _getCurrentTick real body: sqrtPriceX96 == 0 returns 0
    function testInternalGetCurrentTick_returnsZeroGivenSqrtPriceZero() public {
        PR_SlugCoverageManager_RealGetCurrentTick realSut =
            _deployAndInitRealGetCurrentTick();
        realSut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        PoolKey memory pk = _poolKey(60, address(0));
        PoolManagerSlot0Mock mockPm = new PoolManagerSlot0Mock();
        mockPm.setSlot0ForPool(pk.toId(), 0, 0, 0, 0);
        int24 tick =
            realSut.exposed_getCurrentTick(pk, IPoolManager(address(mockPm)));
        assertEq(tick, 0);
    }

    /// @dev Covers _getCurrentTick real body: StateLibrary.getSlot0 and TickMath.getTickAtSqrtPrice
    function testInternalGetCurrentTick_returnsTickGivenMockSlot0NonZero()
        public
    {
        PR_SlugCoverageManager_RealGetCurrentTick realSut =
            _deployAndInitRealGetCurrentTick();
        realSut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        PoolKey memory pk = _poolKey(60, address(0));
        int24 expectedTick = 100;
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(expectedTick);
        PoolManagerSlot0Mock mockPm = new PoolManagerSlot0Mock();
        mockPm.setSlot0ForPool(pk.toId(), sqrtPriceX96, expectedTick, 0, 0);
        int24 tick =
            realSut.exposed_getCurrentTick(pk, IPoolManager(address(mockPm)));
        assertEq(tick, expectedTick);
    }

    function _deployAndInitRealGetCurrentTick()
        internal
        returns (PR_SlugCoverageManager_RealGetCurrentTick realSut)
    {
        realSut = new PR_SlugCoverageManager_RealGetCurrentTick();
        realSut = PR_SlugCoverageManager_RealGetCurrentTick(
            Clones.clone(address(realSut))
        );
        _setUpOrchestrator(realSut);
        PR_ISlugCoverageManager.RebalancingConfig memory rebalancingConfig =
            PR_ISlugCoverageManager.RebalancingConfig({
                slugRangeWidth: 120,
                slugsAhead: 5,
                maxSupply: 1e24
            });
        realSut.init(_orchestrator, _METADATA, abi.encode(rebalancingConfig));
        address[] memory deps = new address[](3);
        deps[0] = address(liquidityOperatorMock);
        deps[1] = address(curveCalculatorMock);
        deps[2] = address(liquidityParamsMock);
        realSut.supplyDependencies(deps);
    }

    //--------------------------------------------------------------------------
    // Tests: _calculateLimitedSlugCount (exposed, pure)

    function testInternalCalculateLimitedSlugCount_limitsByGammaGivenCountGteMaxSlugs()
        public
        view
    {
        assertEq(sut.exposed_calculateLimitedSlugCount(10, 600, 120), 4);
    }

    function testInternalCalculateLimitedSlugCount_returnsSlugsAheadGivenCountLtMaxSlugs()
        public
        view
    {
        assertEq(sut.exposed_calculateLimitedSlugCount(3, 600, 120), 3);
    }

    function testInternalCalculateLimitedSlugCount_returnsZeroGivenMaxSlugsZero()
        public
        view
    {
        assertEq(sut.exposed_calculateLimitedSlugCount(5, 100, 120), 0);
    }

    //--------------------------------------------------------------------------
    // Tests: _calculateSlugIndex (exposed, pure)

    function testInternalCalculateSlugIndex_returnsIndexForPositiveTicks()
        public
        view
    {
        assertEq(sut.exposed_calculateSlugIndex(120, 240, 0, 120), 2);
        assertEq(sut.exposed_calculateSlugIndex(0, 120, 0, 120), 1);
    }

    function testInternalCalculateSlugIndex_returnsIndexForNegativeTicks()
        public
        view
    {
        assertEq(sut.exposed_calculateSlugIndex(-240, -120, 0, 120), 2);
    }

    //--------------------------------------------------------------------------
    // Tests: _getAmountsForLiquidity (exposed, pure)

    function testInternalGetAmountsForLiquidity_returnsZeroGivenZeroLiquidity()
        public
        view
    {
        (uint a0, uint a1) =
            sut.exposed_getAmountsForLiquidity(-100, 100, 0, 1e18);
        assertEq(a0, 0);
        assertEq(a1, 0);
    }

    function testInternalGetAmountsForLiquidity_returnsOnlyAmount0WhenPriceBelowRange()
        public
        view
    {
        int24 tickLower = -100;
        int24 tickUpper = 100;
        uint128 liquidity = 1e18;
        uint160 sqrtPriceBelowRange = TickMath.getSqrtPriceAtTick(-200);
        (uint amount0, uint amount1) = sut.exposed_getAmountsForLiquidity(
            tickLower, tickUpper, liquidity, sqrtPriceBelowRange
        );
        assertGt(amount0, 0);
        assertEq(amount1, 0);
    }

    function testInternalGetAmountsForLiquidity_returnsBothAmountsWhenPriceInsideRange()
        public
        view
    {
        int24 tickLower = -100;
        int24 tickUpper = 100;
        uint128 liquidity = 1e18;
        uint160 sqrtPriceInside = TickMath.getSqrtPriceAtTick(0);
        (uint amount0, uint amount1) = sut.exposed_getAmountsForLiquidity(
            tickLower, tickUpper, liquidity, sqrtPriceInside
        );
        assertGt(amount0, 0);
        assertGt(amount1, 0);
    }

    function testInternalGetAmountsForLiquidity_returnsOnlyAmount1WhenPriceAboveRange()
        public
        view
    {
        int24 tickLower = -100;
        int24 tickUpper = 100;
        uint128 liquidity = 1e18;
        uint160 sqrtPriceAboveRange = TickMath.getSqrtPriceAtTick(200);
        (uint amount0, uint amount1) = sut.exposed_getAmountsForLiquidity(
            tickLower, tickUpper, liquidity, sqrtPriceAboveRange
        );
        assertEq(amount0, 0);
        assertGt(amount1, 0);
    }

    /// @dev Covers _getAmountsForLiquidity boundary: sqrtPriceX96_ == sqrtPriceAX96 (price at lower bound = below range branch).
    function testInternalGetAmountsForLiquidity_returnsOnlyAmount0WhenPriceEqualsLowerBound()
        public
        view
    {
        int24 tickLower = -100;
        int24 tickUpper = 100;
        uint128 liquidity = 1e18;
        uint160 sqrtPriceAtLower = TickMath.getSqrtPriceAtTick(tickLower);
        (uint amount0, uint amount1) = sut.exposed_getAmountsForLiquidity(
            tickLower, tickUpper, liquidity, sqrtPriceAtLower
        );
        assertGt(amount0, 0);
        assertEq(amount1, 0);
    }

    //--------------------------------------------------------------------------
    // Tests: Public view functions (getRange, getSlugTokenId, getSlugCount, etc.)

    function testPublicGetSlugTokenIds_returnsArrayAfterInitialSeed() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        uint[] memory ids = sut.getSlugTokenIds();
        assertEq(ids.length, 4);
        assertEq(ids[0], 1);
    }

    function testPublicGetRange_returnsTicksForToken0GivenIsToken0() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 1e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 1e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        (int24 lower, int24 upper) = sut.getRange(0);
        assertEq(lower, 0);
        assertEq(upper, 120);
        (lower, upper) = sut.getRange(1);
        assertEq(lower, 120);
        assertEq(upper, 240);
    }

    function testPublicGetSlugCount_returnsZeroGivenNoSlugs() public view {
        assertEq(sut.getSlugCount(), 0);
    }

    function testPublicRebalancingConfig_returnsConfigFromInit() public view {
        PR_ISlugCoverageManager.RebalancingConfig memory cfg =
            sut.rebalancingConfig();
        assertEq(cfg.slugRangeWidth, 120);
        assertEq(cfg.slugsAhead, 5);
    }

    function testPublicGetSlugTokenId_returnsTokenIdAfterInitialSeed() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        assertEq(sut.getSlugTokenId(0), 1);
        assertEq(sut.getSlugCount(), 4);
    }

    function testPublicGetRange_returnsTicksForToken1GivenIsToken1() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: false,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        (int24 lower, int24 upper) = sut.getRange(0);
        assertEq(lower, -120);
        assertEq(upper, 0);
    }

    function testPublicGetUpperSlugBoundary_returnsBoundaryAfterInitialSeedToken0()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        assertEq(sut.getUpperSlugBoundary(), 480);
    }

    function testPublicGetLowerSlugBoundary_returnsBoundaryAfterInitialSeedToken1()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: false,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        assertEq(sut.getLowerSlugBoundary(), -480);
    }

    //--------------------------------------------------------------------------
    // Tests: initialSeed reverts

    function testExternalInitialSeed_revertsGivenPoolNotInitialized() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(0, address(0)), makeAddr("hook"));
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        vm.expectRevert(PR_ISlugCoverageManager.PoolNotInitialized.selector);
        sut.initialSeed(ctx);
    }

    function testExternalInitialSeed_revertsGivenSlugsAlreadySeeded() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        vm.expectRevert(PR_ISlugCoverageManager.SlugsAlreadySeeded.selector);
        sut.initialSeed(ctx);
    }

    function testExternalInitialSeed_revertsGivenInvalidRebalancingConfig()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        PR_ISlugCoverageManager.RebalancingConfig memory badConfig =
            PR_ISlugCoverageManager.RebalancingConfig({
                slugRangeWidth: 1_000_000,
                slugsAhead: 10,
                maxSupply: 1e24
            });
        address impl = address(new PR_SlugCoverageManager_Exposed());
        PR_SlugCoverageManager_Exposed badSut =
            PR_SlugCoverageManager_Exposed(Clones.clone(impl));
        _setUpOrchestrator(badSut);
        badSut.init(_orchestrator, _METADATA, abi.encode(badConfig));
        address[] memory deps = new address[](3);
        deps[0] = address(liquidityOperatorMock);
        deps[1] = address(curveCalculatorMock);
        deps[2] = address(liquidityParamsMock);
        badSut.supplyDependencies(deps);
        _orchestrator.addModuleForTesting(address(this));
        badSut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 100e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(badSut), 100e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 10_000_000
            });
        vm.expectRevert(
            PR_ISlugCoverageManager.InvalidRebalancingConfig.selector
        );
        badSut.initialSeed(ctx);
    }

    function testExternalInitialSeed_revertsGivenCallerNotModule() public {
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        vm.prank(makeAddr("random"));
        vm.expectRevert(
            abi.encodeWithSelector(
                PR_ISlugCoverageManager.NotActiveModule.selector,
                makeAddr("random")
            )
        );
        sut.initialSeed(ctx);
    }

    //--------------------------------------------------------------------------
    // Tests: _transferCurveTokensForSlug (exposed)

    /* Test _transferCurveTokensForSlug() internal
        ├── Given curveTokenAddr_ is address(0)
        │   └── When _transferCurveTokensForSlug is called
        │       └── Then it should return true (mock path)
        ├── Given curveTokenAddr_ is non-zero
        │   ├── And liquidityOperator already has balance >= curveTokenAmount_
        │   │   └── When _transferCurveTokensForSlug is called
        │   │       └── Then it should return true without transferring
        │   ├── And hook has insufficient balance
        │   │   └── When _transferCurveTokensForSlug is called
        │   │       └── Then it should return false
        │   └── And hook has sufficient balance and approved sut
        │       └── When _transferCurveTokensForSlug is called
        │           └── Then it should transfer and return true
    */

    function testInternalTransferCurveTokensForSlug_returnsTrueGivenCurveTokenZero()
        public
    {
        assertTrue(sut.exposed_transferCurveTokensForSlug(100, address(0)));
    }

    function testInternalTransferCurveTokensForSlug_returnsTrueGivenLiquidityOperatorHasEnoughBalance()
        public
    {
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(address(liquidityOperatorMock), 100);
        assertTrue(sut.exposed_transferCurveTokensForSlug(100, address(_token)));
        assertEq(_token.balanceOf(address(liquidityOperatorMock)), 100);
    }

    function testInternalTransferCurveTokensForSlug_returnsFalseGivenHookInsufficientBalance()
        public
    {
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 50);
        vm.prank(hookAddr);
        _token.approve(address(sut), 50);
        assertFalse(
            sut.exposed_transferCurveTokensForSlug(100, address(_token))
        );
    }

    function testInternalTransferCurveTokensForSlug_returnsTrueAndTransfersGivenHookHasEnoughBalance()
        public
    {
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 100);
        vm.prank(hookAddr);
        _token.approve(address(sut), 100);
        assertTrue(sut.exposed_transferCurveTokensForSlug(100, address(_token)));
        assertEq(_token.balanceOf(address(liquidityOperatorMock)), 100);
        assertEq(_token.balanceOf(hookAddr), 0);
    }

    //--------------------------------------------------------------------------
    // Tests: _getMostSlugsBehind (exposed)

    function testInternalGetMostSlugsBehind_returnsEmptyGivenNoSlugs()
        public
        view
    {
        (uint[] memory tokenIds, uint count) =
            sut.exposed_getMostSlugsBehind(0, 5);
        assertEq(count, 0);
        assertEq(tokenIds.length, 0);
    }

    function testInternalGetMostSlugsBehind_returnsSlugsBehindCurrentTick()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        (uint[] memory tokenIds, uint count) =
            sut.exposed_getMostSlugsBehind(1000, 10);
        assertEq(count, 4);
        assertEq(tokenIds[0], 1);
    }

    //--------------------------------------------------------------------------
    // Tests: finishSlugs reverts

    //--------------------------------------------------------------------------
    // Tests: maintainProactiveCoverage

    function testExternalMaintainProactiveCoverage_returnsEarlyGivenCurrentTickZero()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        sut.setMockCurrentTick(0);
        PR_ISlugCoverageManager.ProactiveCoverageContext memory ctx =
            PR_ISlugCoverageManager.ProactiveCoverageContext({
                curveToken: address(_token),
                poolKey: _poolKey(60, address(0)),
                poolManager: IPoolManager(address(0)),
                startingTick: 0,
                gamma: 600
            });
        sut.maintainProactiveCoverage(ctx, false);
    }

    /// @dev Full maintainProactiveCoverage path with mocked tick (no real PoolManager).
    function testExternalMaintainProactiveCoverage_createsNewSlugsGivenIsToken0AndMockedTick()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        assertEq(sut.getSlugCount(), 4);
        assertEq(sut.getUpperSlugBoundary(), 480);

        sut.setMockCurrentTick(60);
        PR_ISlugCoverageManager.ProactiveCoverageContext memory ctx =
            PR_ISlugCoverageManager.ProactiveCoverageContext({
                curveToken: address(_token),
                poolKey: _poolKey(60, address(0)),
                poolManager: IPoolManager(address(0)),
                startingTick: 0,
                gamma: 600
            });
        sut.maintainProactiveCoverage(ctx, false);

        assertEq(sut.getSlugCount(), 5);
        assertEq(sut.getUpperSlugBoundary(), 600);
    }

    /// @dev Full maintainProactiveCoverage path with mocked tick (no real PoolManager).
    function testExternalMaintainProactiveCoverage_createsNewSlugsGivenIsToken1AndMockedTick()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: false,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        assertEq(sut.getSlugCount(), 4);
        assertEq(sut.getLowerSlugBoundary(), -480);

        sut.setMockCurrentTick(60);
        PR_ISlugCoverageManager.ProactiveCoverageContext memory ctx =
            PR_ISlugCoverageManager.ProactiveCoverageContext({
                curveToken: address(_token),
                poolKey: _poolKey(60, address(0)),
                poolManager: IPoolManager(address(0)),
                startingTick: 0,
                gamma: 600
            });
        sut.maintainProactiveCoverage(ctx, false);

        assertEq(sut.getSlugCount(), 5);
        assertEq(sut.getLowerSlugBoundary(), -600);
    }

    /* Test _maintainUpperCoverageInternal / _maintainLowerCoverageInternal via Exposed
        (maintainProactiveCoverage logic without real PoolManager).
        We build InternalProactiveCoverageContext and call the exposed internals directly.
    */

    function testExternalMaintainProactiveCoverage_createsNewSlugsGivenIsToken0AndInternalContext()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        uint24 countBefore = sut.getSlugCount();
        int24 upperBefore = sut.getUpperSlugBoundary();
        assertEq(countBefore, 4);
        assertEq(upperBefore, 480);
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory
            internalCtx;
        internalCtx.curveToken = address(_token);
        internalCtx.currentTick = 0;
        internalCtx.slugRangeWidth = 120;
        internalCtx.startingTick = 0;
        internalCtx.gamma = 600;
        internalCtx.targetBound = 600;
        sut.exposed_maintainUpperCoverageInternal(internalCtx, false);
        assertEq(sut.getSlugCount(), 5);
        assertEq(sut.getUpperSlugBoundary(), 600);
    }

    function testExternalMaintainProactiveCoverage_createsNewSlugsGivenIsToken1AndInternalContext()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: false,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        uint24 countBefore = sut.getSlugCount();
        int24 lowerBefore = sut.getLowerSlugBoundary();
        assertEq(countBefore, 4);
        assertEq(lowerBefore, -480);
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory
            internalCtx;
        internalCtx.curveToken = address(_token);
        internalCtx.currentTick = 0;
        internalCtx.slugRangeWidth = 120;
        internalCtx.startingTick = 0;
        internalCtx.gamma = 600;
        internalCtx.targetBound = -600;
        sut.exposed_maintainLowerCoverageInternal(internalCtx, false);
        assertEq(sut.getSlugCount(), 5);
        assertEq(sut.getLowerSlugBoundary(), -600);
    }

    function testInternalMaintainUpperCoverageInternal_breaksWhenCreateNewSlugReturnsFalseAfterFirst()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        assertEq(sut.getUpperSlugBoundary(), 480);
        sut.setForceCreateNewSlugToFailAfterFirst(true);
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory
            internalCtx;
        internalCtx.curveToken = address(_token);
        internalCtx.currentTick = 0;
        internalCtx.slugRangeWidth = 120;
        internalCtx.startingTick = 0;
        internalCtx.gamma = 600;
        internalCtx.targetBound = 600;
        sut.exposed_maintainUpperCoverageInternal(internalCtx, false);
        assertEq(sut.getUpperSlugBoundary(), 600);
        assertEq(sut.getSlugCount(), 5);
    }

    function testInternalCreateNewSlug_returnsFalseWhenTransferCurveTokensForSlugFails()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        assertEq(sut.getUpperSlugBoundary(), 480);
        sut.setForceTransferCurveToFail(true);
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory
            internalCtx;
        internalCtx.curveToken = address(_token);
        internalCtx.currentTick = 0;
        internalCtx.slugRangeWidth = 120;
        internalCtx.startingTick = 0;
        internalCtx.gamma = 600;
        internalCtx.targetBound = 600;
        sut.exposed_maintainUpperCoverageInternal(internalCtx, false);
        assertEq(sut.getUpperSlugBoundary(), 480);
        assertEq(sut.getSlugCount(), 4);
    }

    function testInternalMaintainLowerCoverageInternal_breaksWhenCreateNewSlugReturnsFalseAfterFirst()
        public
    {
        _orchestrator.addModuleForTesting(address(this));
        address hookAddr = makeAddr("hook");
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), hookAddr);
        _token.mint(hookAddr, 20e18);
        vm.prank(hookAddr);
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory seedCtx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: false,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(seedCtx);
        assertEq(sut.getLowerSlugBoundary(), -480);
        sut.setForceCreateNewSlugToFailAfterFirst(true);
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory
            internalCtx;
        internalCtx.curveToken = address(_token);
        internalCtx.currentTick = 0;
        internalCtx.slugRangeWidth = 120;
        internalCtx.startingTick = 0;
        internalCtx.gamma = 600;
        internalCtx.targetBound = -600;
        sut.exposed_maintainLowerCoverageInternal(internalCtx, false);
        assertEq(sut.getLowerSlugBoundary(), -600);
        assertEq(sut.getSlugCount(), 5);
    }

    //--------------------------------------------------------------------------
    // Tests: finishSlugs reverts

    function testExternalFinishSlugs_revertsGivenCallerNotModule() public {
        _orchestrator.addModuleForTesting(address(this));
        sut.setPoolKeyAndHook(_poolKey(60, address(0)), makeAddr("hook"));
        _token.mint(makeAddr("hook"), 20e18);
        vm.prank(makeAddr("hook"));
        _token.approve(address(sut), 20e18);
        PR_ISlugCoverageManager.InitialSeedContext memory ctx =
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: true,
                startingTick: 0,
                curveToken: address(_token),
                gamma: 600
            });
        sut.initialSeed(ctx);
        vm.prank(makeAddr("random"));
        vm.expectRevert(
            abi.encodeWithSelector(
                PR_ISlugCoverageManager.NotActiveModule.selector,
                makeAddr("random")
            )
        );
        sut.finishSlugs(0);
    }
}
