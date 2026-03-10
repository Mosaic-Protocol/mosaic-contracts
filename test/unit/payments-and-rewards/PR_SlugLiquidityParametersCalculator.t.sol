// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {ModuleTest} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";

import {
    PR_ISlugLiquidityParametersCalculator
} from "@pr/interfaces/PR_ISlugLiquidityParametersCalculator.sol";
import {
    PR_SlugLiquidityParametersCalculator
} from "@pr/PR_SlugLiquidityParametersCalculator.sol";

/* Test PR_SlugLiquidityParametersCalculator
    ├── Given supportsInterface(interfaceId) is called
    │   ├── And interfaceId is PR_ISlugLiquidityParametersCalculator
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   └── And interfaceId is unknown
    │       └── When the function is called
    │           └── Then it should return false
    ├── Given init() is called
    │   ├── When the function is called with valid orchestrator
    │   │   └── Then it should set orchestrator
    │   └── When init() is called again
    │       └── Then it should revert InvalidInitialization
    └── Given calculateLiquidity(lower_, upper_, curveTokenAmount_, collateralTokenAmount_, isToken0_) is called
        ├── And curveTokenAmount_ > 0 and isToken0_ is true
        │   └── When the function is called
        │       └── Then it should return liquidity from amount0 (curve token)
        ├── And curveTokenAmount_ > 0 and isToken0_ is false
        │   └── When the function is called
        │       └── Then it should return liquidity from amount1 (curve token)
        ├── And curveTokenAmount_ is 0 and collateralTokenAmount_ > 0 and isToken0_ is true
        │   └── When the function is called
        │       └── Then it should return liquidity from amount1 (collateral token)
        ├── And curveTokenAmount_ is 0 and collateralTokenAmount_ > 0 and isToken0_ is false
        │   └── When the function is called
        │       └── Then it should return liquidity from amount0 (collateral token)
        └── And both curveTokenAmount_ and collateralTokenAmount_ are 0
            └── When the function is called
                └── Then it should return 0
*/
contract PR_SlugLiquidityParametersCalculator_Test is ModuleTest {
    PR_SlugLiquidityParametersCalculator sut;

    int24 constant LOWER_TICK = -120;
    int24 constant UPPER_TICK = 0;
    uint constant CURVE_AMOUNT = 1e18;
    uint constant COLLATERAL_AMOUNT = 1e18;

    function setUp() public {
        address impl = address(new PR_SlugLiquidityParametersCalculator());
        sut = PR_SlugLiquidityParametersCalculator(Clones.clone(impl));

        _setUpOrchestrator(sut);

        sut.init(_orchestrator, _METADATA, bytes(""));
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

    function testPublicSupportsInterface_returnsTrueGivenPR_ISlugLiquidityParametersCalculator()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(
                type(PR_ISlugLiquidityParametersCalculator).interfaceId
            )
        );
    }

    function testPublicSupportsInterface_returnsFalseGivenUnknownInterface()
        public
        view
    {
        assertFalse(sut.supportsInterface(0xffffffff));
    }

    //--------------------------------------------------------------------------
    // Tests: calculateLiquidity

    function testPublicCalculateLiquidity_returnsLiquidityFromAmount0GivenCurveTokenAndIsToken0()
        public
        view
    {
        uint128 liq = sut.calculateLiquidity(
            LOWER_TICK, UPPER_TICK, CURVE_AMOUNT, 0, true
        );
        assertTrue(liq > 0);
    }

    function testPublicCalculateLiquidity_returnsLiquidityFromAmount1GivenCurveTokenAndIsToken1()
        public
        view
    {
        uint128 liq = sut.calculateLiquidity(
            LOWER_TICK, UPPER_TICK, CURVE_AMOUNT, 0, false
        );
        assertTrue(liq > 0);
    }

    function testPublicCalculateLiquidity_returnsLiquidityFromAmount1GivenCollateralTokenAndIsToken0()
        public
        view
    {
        uint128 liq = sut.calculateLiquidity(
            LOWER_TICK, UPPER_TICK, 0, COLLATERAL_AMOUNT, true
        );
        assertTrue(liq > 0);
    }

    function testPublicCalculateLiquidity_returnsLiquidityFromAmount0GivenCollateralTokenAndIsToken1()
        public
        view
    {
        uint128 liq = sut.calculateLiquidity(
            LOWER_TICK, UPPER_TICK, 0, COLLATERAL_AMOUNT, false
        );
        assertTrue(liq > 0);
    }

    function testPublicCalculateLiquidity_returnsZeroGivenBothAmountsZero()
        public
        view
    {
        uint128 liq = sut.calculateLiquidity(LOWER_TICK, UPPER_TICK, 0, 0, true);
        assertEq(liq, 0);
    }

    function testPublicCalculateLiquidity_curveTokenTakesPrecedenceGivenBothAmountsNonZero()
        public
        view
    {
        uint128 liqBoth = sut.calculateLiquidity(
            LOWER_TICK, UPPER_TICK, CURVE_AMOUNT, COLLATERAL_AMOUNT, true
        );
        uint128 liqCurveOnly = sut.calculateLiquidity(
            LOWER_TICK, UPPER_TICK, CURVE_AMOUNT, 0, true
        );
        assertEq(liqBoth, liqCurveOnly);
        assertTrue(liqBoth > 0);
    }

    function testPublicCalculateLiquidity_returnsDifferentLiquidityGivenDifferentTickRange()
        public
        view
    {
        uint128 liqNarrow =
            sut.calculateLiquidity(-60, 60, CURVE_AMOUNT, 0, true);
        uint128 liqWide =
            sut.calculateLiquidity(-600, 600, CURVE_AMOUNT, 0, true);
        assertTrue(liqNarrow > 0);
        assertTrue(liqWide > 0);
        assertTrue(liqNarrow != liqWide);
    }
}
