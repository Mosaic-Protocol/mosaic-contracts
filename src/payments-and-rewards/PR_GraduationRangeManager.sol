// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External
import {IERC20} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {FixedPoint96} from "v4-core/libraries/FixedPoint96.sol";
import {FullMath} from "v4-core/libraries/FullMath.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {
    LiquidityAmounts
} from "v4-periphery/src/libraries/LiquidityAmounts.sol";

// Internal
import {CP_Module} from "@cp/CP_Module.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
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
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";

/**
 * @title   Mosaic Graduation Range Manager
 *
 * @notice  This contract manages the creation of a graduation range for the pool.
 *
 * @dev     Handles creation of two-sided liquidity range for transition to AMM.
 *          Implements {PR_IGraduationRangeManager} interface.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.0.0
 *
 * @author  Mosaic
 */
contract PR_GraduationRangeManager is
    PR_IGraduationRangeManager,
    CP_Module,
    B_DependencyReceiver
{
    using SafeERC20 for IERC20;
    using PoolIdLibrary for PoolKey;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId_ == type(PR_IGraduationRangeManager).interfaceId
            || interfaceId_ == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    // ========================================================================
    // Storage

    // ------------------------------------------------------------------------
    // State Variables

    /// @dev Graduation range token ID
    uint public graduationRangeTokenId = 0;

    /// @dev Graduation range lower tick
    int24 public graduationRangeLower = 0;

    /// @dev Graduation range upper tick
    int24 public graduationRangeUpper = 0;

    /// @dev Graduation configuration (targetTokenSells and targetPrice).
    PR_IGraduationRangeManager.GraduationConfig private _graduationConfig;

    /// @dev Slug Coverage Manager for managing slug operations
    PR_ISlugCoverageManager public slugCoverageManager;

    /// @dev Liquidity Operator for minting positions
    PR_IV4LiquidityOperator public liquidityOperator;

    /// @dev Storage gap for future upgrades
    uint[50] private __gap;

    // ========================================================================
    // Modifiers

    /// @dev Verifies that the caller is an active module.
    /// @param module_ The address of the module.
    modifier onlyModule(address module_) {
        _onlyModule(module_);
        _;
    }

    // ========================================================================
    // Initialization

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData
    ) external override(CP_IModule, CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
        if (configData.length > 0) {
            _graduationConfig = abi.decode(
                configData, (PR_IGraduationRangeManager.GraduationConfig)
            );
        }
    }

    // ========================================================================
    // Dependency Receiver Functions

    /// @inheritdoc B_DependencyReceiver
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds_, uint8 writeIndex_)
    {
        (interfaceIds_, writeIndex_) =
            super._getDependencyInterfaceIds(extraSize_ + 2);
        interfaceIds_[writeIndex_] = type(PR_ISlugCoverageManager).interfaceId;
        writeIndex_++;
        interfaceIds_[writeIndex_] = type(PR_IV4LiquidityOperator).interfaceId;
        writeIndex_++;
    }

    /// @inheritdoc B_DependencyReceiver
    function _supplyDependencies(address[] memory dependencies_)
        internal
        virtual
        override
        returns (uint8 readIndex_)
    {
        readIndex_ = super._supplyDependencies(dependencies_);
        slugCoverageManager = PR_ISlugCoverageManager(dependencies_[readIndex_]);
        readIndex_++;
        liquidityOperator = PR_IV4LiquidityOperator(dependencies_[readIndex_]);
        readIndex_++;
    }

    // ========================================================================
    // Public Functions - Getter Functions

    /// @inheritdoc PR_IGraduationRangeManager
    function graduationConfig()
        external
        view
        override
        returns (PR_IGraduationRangeManager.GraduationConfig memory)
    {
        return _graduationConfig;
    }

    // ========================================================================
    // Public Functions - Mutating Functions

    /// @inheritdoc PR_IGraduationRangeManager
    function checkAndHandleGraduation(
        PR_IGraduationRangeManager.GraduationContext memory context_
    )
        external
        override
        onlyModule(_msgSender())
        returns (PR_IGraduationRangeManager
                    .GraduationCheckResult memory result_)
    {
        if (
            _graduationConfig.targetTokenSells != 0
                && context_.totalTokensSold
                    >= _graduationConfig.targetTokenSells
        ) {
            return _executeGraduationHandling(context_);
        }
        if (_graduationConfig.targetPrice != 0) {
            uint currentCollateralPerCurveToken18 =
                _getPoolPriceCollateralPerCurveToken18(
                    context_.poolManager,
                    context_.poolKey.toId(),
                    context_.tokenConfig.isToken0
                );
            if (
                currentCollateralPerCurveToken18
                    >= _graduationConfig.targetPrice
            ) {
                return _executeGraduationHandling(context_);
            }
        }
        return result_;
    }

    // ========================================================================
    // Internal Functions

    /// @notice Execute graduation: set result, finish slugs, create graduation range.
    /// @dev Split out so the graduated path can be unit-tested without going through the public check.
    function _executeGraduationHandling(
        PR_IGraduationRangeManager.GraduationContext memory context_
    )
        internal
        returns (PR_IGraduationRangeManager
                    .GraduationCheckResult memory result_)
    {
        result_.graduated = true;
        result_.remainingReserves = context_.totalProceeds;
        result_.remainingTokens =
            IERC20(context_.tokenConfig.curveToken).balanceOf(context_.hook);

        (, int24 currentTick,,) =
            _getPoolSlot0(context_.poolManager, context_.poolKey.toId());
        slugCoverageManager.finishSlugs(currentTick);

        _createGraduationRange(context_, false);
    }

    /// @notice Get pool slot0 (sqrtPriceX96, currentTick, protocolFee, lpFee)
    /// @dev Virtual so tests can override to inject mock values without a real PoolManager
    function _getPoolSlot0(IPoolManager poolManager_, PoolId poolId_)
        internal
        view
        virtual
        returns (
            uint160 sqrtPriceX96_,
            int24 tick_,
            uint24 protocolFee_,
            uint24 lpFee_
        )
    {
        return StateLibrary.getSlot0(poolManager_, poolId_);
    }

    /// @notice Get current pool price as collateral per curveToken (18 decimals).
    /// @dev In Uniswap V4, sqrtPriceX96 = sqrt(token1/token0) * 2^96.
    ///      If isToken0: curveToken is token0, collateral is token1, so collateral per curveToken = token1/token0.
    ///      If !isToken0: curveToken is token1, collateral is token0, so collateral per curveToken = token0/token1 = 1/(token1/token0).
    /// @param poolManager_ Pool manager to read slot0 from.
    /// @param poolId_ Pool id.
    /// @param isToken0_ True when curveToken is token0 (collateral is token1).
    /// @return price18_ Collateral per 1 curveToken in 18 decimals (1e18 = 1:1).
    function _getPoolPriceCollateralPerCurveToken18(
        IPoolManager poolManager_,
        PoolId poolId_,
        bool isToken0_
    ) internal view virtual returns (uint price18_) {
        (uint160 sqrtPriceX96,,,) = _getPoolSlot0(poolManager_, poolId_);
        if (isToken0_) {
            // price = token1/token0 = (sqrtPriceX96 / Q96)^2
            uint priceQ96 =
                FullMath.mulDiv(sqrtPriceX96, sqrtPriceX96, FixedPoint96.Q96);
            price18_ = FullMath.mulDiv(priceQ96, 1e18, FixedPoint96.Q96);
        } else {
            // collateral per curveToken = token0/token1 = 1/(token1/token0)
            uint denom =
                FullMath.mulDiv(sqrtPriceX96, sqrtPriceX96, FixedPoint96.Q96);
            if (denom == 0) return 0; // price too low (sqrtPriceX96^2 < Q96), treat as target not reached
            price18_ = FullMath.mulDiv(1e18, FixedPoint96.Q96, denom);
        }
        return price18_;
    }

    /// @notice Create graduation range
    function _createGraduationRange(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        bool useWithoutUnlock_
    ) internal returns (bool created_) {
        // Execute creation
        created_ = _executeGraduationRangeCreation(context_, useWithoutUnlock_);
    }

    /// @notice Execute graduation range creation
    function _executeGraduationRangeCreation(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        bool useWithoutUnlock_
    ) internal returns (bool) {
        GraduationTicksAndPrices memory ticksAndPrices =
            _calculateTicksAndPrices(context_);

        GraduationLiquidityValues memory liqValues =
            _calculateGraduationLiquidityWithBalances(ticksAndPrices, context_);

        // If insufficient collateral, try burning the most behind slug
        if (liqValues.liquidity == 0) {
            revert("GRAD: Insufficient balance");
        }

        graduationRangeTokenId = _mintGraduationPosition(
            context_, ticksAndPrices, liqValues, useWithoutUnlock_
        );

        // Save range ticks for later retrieval
        if (graduationRangeTokenId > 0) {
            graduationRangeLower = ticksAndPrices.rangeLower;
            graduationRangeUpper = ticksAndPrices.rangeUpper;
        }

        return graduationRangeTokenId > 0;
    }

    /// @notice Calculate ticks and prices for graduation range
    /// @dev Creates a very wide range in the "ahead" direction from current tick
    ///      For token0: range from currentTick to MAX_TICK (full range ahead)
    ///      For token1: range from MIN_TICK to currentTick (full range ahead)
    function _calculateTicksAndPrices(
        PR_IGraduationRangeManager.GraduationContext memory context_
    ) internal view returns (GraduationTicksAndPrices memory result_) {
        PoolId poolId = context_.poolKey.toId();

        // Get current tick and sqrtPrice from pool
        (uint160 sqrtPriceX96, int24 currentTick,,) =
            _getPoolSlot0(context_.poolManager, poolId);

        // Align current tick to spacing
        int24 alignedCurrentTick =
            _alignTickToSpacing(currentTick, context_.poolKey);

        // Create very wide range in the "ahead" direction
        // Ensure current price is inside the range (not on the boundary)
        int24 tickSpacing = int24(uint24(context_.poolKey.tickSpacing));
        if (context_.tokenConfig.isToken0) {
            // For token0, ahead means higher ticks (positive direction)
            // Range from (alignedCurrentTick - tickSpacing) to MAX_TICK to ensure price is inside
            // Use alignedCurrentTick - tickSpacing to ensure current price is definitely inside
            // This works because alignedCurrentTick <= currentTick, so currentTick > alignedCurrentTick - tickSpacing
            result_.rangeLower = alignedCurrentTick
                > TickMath.MIN_TICK + tickSpacing
                ? alignedCurrentTick - tickSpacing
                : _alignTickToSpacing(
                    TickMath.MIN_TICK + tickSpacing, context_.poolKey
                );
            result_.rangeUpper =
                _alignTickToSpacing(TickMath.MAX_TICK, context_.poolKey);
        } else {
            // For token1, ahead means lower ticks (negative direction)
            // Range must include current tick: rangeLower <= currentTick <= rangeUpper.
            // Use the more negative of (MIN_TICK + spacing, alignedCurrentTick - spacing) so that
            // when currentTick is near MIN_TICK we still have rangeLower <= currentTick.
            int24 minLower =
                _alignTickToSpacing(TickMath.MIN_TICK + tickSpacing, context_.poolKey);
            int24 lowerFromCurrent =
                _alignTickToSpacing(alignedCurrentTick - tickSpacing, context_.poolKey);
            result_.rangeLower = lowerFromCurrent < minLower ? lowerFromCurrent : minLower;
            if (result_.rangeLower < TickMath.MIN_TICK) {
                result_.rangeLower = _alignTickToSpacing(TickMath.MIN_TICK, context_.poolKey);
            }
            result_.rangeUpper = alignedCurrentTick + tickSpacing;
        }

        // Ticks are already aligned above, no need to align again

        // Calculate sqrt prices for the range
        result_.sqrtPriceLowerX96 =
            TickMath.getSqrtPriceAtTick(result_.rangeLower);
        result_.sqrtPriceUpperX96 =
            TickMath.getSqrtPriceAtTick(result_.rangeUpper);

        // Ensure lower < upper. Unreachable in production: for token1 this would require
        // alignedCurrentTick + tickSpacing < align(MIN_TICK + tickSpacing), i.e. currentTick < MIN_TICK.
        // Pool tick is always in [MIN_TICK, MAX_TICK] in Uniswap; kept defensive for reuse or invariant change.
        if (result_.sqrtPriceLowerX96 > result_.sqrtPriceUpperX96) {
            (result_.sqrtPriceLowerX96, result_.sqrtPriceUpperX96) =
            (result_.sqrtPriceUpperX96, result_.sqrtPriceLowerX96);
        }

        // Use current price for liquidity calculation
        result_.sqrtPriceAtGraduationX96 = sqrtPriceX96;
    }

    /// @notice Calculate graduation range liquidity with balances
    function _calculateGraduationLiquidityWithBalances(
        GraduationTicksAndPrices memory ticksAndPrices_,
        PR_IGraduationRangeManager.GraduationContext memory context_
    ) internal view returns (GraduationLiquidityValues memory) {
        (uint totalCurveBalance, uint totalCollateralBalance) =
            _getTotalBalances(context_);

        if (totalCurveBalance == 0 || totalCollateralBalance == 0) {
            return GraduationLiquidityValues({
                liquidity: 0, usedCurveTokens: 0, usedCollateral: 0
            });
        }

        return _calculateGraduationLiquidity(
            ticksAndPrices_,
            totalCurveBalance,
            totalCollateralBalance,
            context_.tokenConfig.isToken0
        );
    }

    /// @notice Get total balances from liquidityOperator and hook
    function _getTotalBalances(
        PR_IGraduationRangeManager.GraduationContext memory context_
    )
        internal
        view
        returns (uint totalCurveBalance_, uint totalCollateralBalance_)
    {
        totalCurveBalance_ = IERC20(context_.tokenConfig.curveToken)
            .balanceOf(address(liquidityOperator))
        + IERC20(context_.tokenConfig.curveToken).balanceOf(context_.hook);
        totalCollateralBalance_ = IERC20(context_.tokenConfig.collateralToken)
            .balanceOf(address(liquidityOperator))
        + IERC20(context_.tokenConfig.collateralToken).balanceOf(context_.hook);
    }

    /// @notice Calculate graduation range liquidity and token amounts
    function _calculateGraduationLiquidity(
        GraduationTicksAndPrices memory ticksAndPrices_,
        uint hookCurveBalance_,
        uint hookCollateralBalance_,
        bool isToken0_
    ) internal pure returns (GraduationLiquidityValues memory result_) {
        // TODO: maybe this method could be simplified, check SimulatePoolProgressionBase._getLiquiditySlugFromTokenIdAndRange

        // Calculate maximum liquidity
        uint128 maxLiquidity = LiquidityAmounts.getLiquidityForAmounts(
            ticksAndPrices_.sqrtPriceAtGraduationX96,
            ticksAndPrices_.sqrtPriceLowerX96,
            ticksAndPrices_.sqrtPriceUpperX96,
            isToken0_ ? hookCurveBalance_ : hookCollateralBalance_,
            isToken0_ ? hookCollateralBalance_ : hookCurveBalance_
        );

        // Calculate needed amounts based on current price
        // This ensures we get both token0 and token1 when price is inside the range
        (uint neededAmount0, uint neededAmount1) = _getAmountsForLiquidity(
            ticksAndPrices_.sqrtPriceAtGraduationX96,
            ticksAndPrices_.sqrtPriceLowerX96,
            ticksAndPrices_.sqrtPriceUpperX96,
            maxLiquidity
        );

        // Map and limit to available balances
        result_.usedCurveTokens = isToken0_
            ? (neededAmount0 < hookCurveBalance_
                    ? neededAmount0
                    : hookCurveBalance_)
            : (neededAmount1 < hookCurveBalance_
                    ? neededAmount1
                    : hookCurveBalance_);
        result_.usedCollateral = isToken0_
            ? (neededAmount1 < hookCollateralBalance_
                    ? neededAmount1
                    : hookCollateralBalance_)
            : (neededAmount0 < hookCollateralBalance_
                    ? neededAmount0
                    : hookCollateralBalance_);

        // Recalculate liquidity with actual amounts
        result_.liquidity = LiquidityAmounts.getLiquidityForAmounts(
            ticksAndPrices_.sqrtPriceAtGraduationX96,
            ticksAndPrices_.sqrtPriceLowerX96,
            ticksAndPrices_.sqrtPriceUpperX96,
            isToken0_ ? result_.usedCurveTokens : result_.usedCollateral,
            isToken0_ ? result_.usedCollateral : result_.usedCurveTokens
        );
    }

    /// @notice Mint graduation position
    function _mintGraduationPosition(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        GraduationTicksAndPrices memory ticksAndPrices_,
        GraduationLiquidityValues memory liqValues_,
        bool useWithoutUnlock_
    ) internal returns (uint tokenId_) {
        if (!_transferCurveTokensForSlug(context_, liqValues_.usedCurveTokens))
        {
            return 0;
        }
        if (!_transferCollateralTokensForSlug(
                context_, liqValues_.usedCollateral
            )) {
            return 0;
        }

        // Renew approvals before minting (required for two-sided liquidity)
        liquidityOperator.renewApprovals(context_.poolKey);

        return _doMintPosition(
            context_, ticksAndPrices_, liqValues_, useWithoutUnlock_
        );
    }

    /// @notice Execute the actual minting
    function _doMintPosition(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        GraduationTicksAndPrices memory ticksAndPrices_,
        GraduationLiquidityValues memory liqValues_,
        bool useWithoutUnlock_
    ) internal returns (uint tokenId_) {
        tokenId_ = context_.tokenConfig.isToken0
            ? liquidityOperator.mintPosition(
                context_.poolKey,
                ticksAndPrices_.rangeLower,
                ticksAndPrices_.rangeUpper,
                liqValues_.liquidity,
                uint128(liqValues_.usedCurveTokens),
                uint128(liqValues_.usedCollateral),
                address(slugCoverageManager),
                useWithoutUnlock_
            )
            : liquidityOperator.mintPosition(
                context_.poolKey,
                ticksAndPrices_.rangeLower,
                ticksAndPrices_.rangeUpper,
                liqValues_.liquidity,
                uint128(liqValues_.usedCollateral),
                uint128(liqValues_.usedCurveTokens),
                address(slugCoverageManager),
                useWithoutUnlock_
            );
    }

    /// @notice Transfer curve tokens to liquidityOperator
    function _transferCurveTokensForSlug(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        uint curveTokenAmount_
    ) internal virtual returns (bool success_) {
        address curveTokenAddr_ = context_.tokenConfig.curveToken;
        if (curveTokenAddr_ == address(0)) {
            return true;
        }
        IERC20 curveToken = IERC20(curveTokenAddr_);

        uint balance = curveToken.balanceOf(address(liquidityOperator));
        if (balance >= curveTokenAmount_) {
            return true;
        }

        uint hookBalance = curveToken.balanceOf(context_.hook);
        if (hookBalance < curveTokenAmount_) {
            return false;
        }

        curveToken.safeTransferFrom(
            context_.hook, address(liquidityOperator), curveTokenAmount_
        );
        return true;
    }

    /// @notice Transfer collateral tokens to liquidityOperator
    function _transferCollateralTokensForSlug(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        uint collateralTokenAmount_
    ) internal virtual returns (bool success_) {
        address collateralTokenAddr_ = context_.tokenConfig.collateralToken;
        if (collateralTokenAddr_ == address(0)) {
            return true;
        }
        IERC20 collateralToken = IERC20(collateralTokenAddr_);

        uint balance = collateralToken.balanceOf(address(liquidityOperator));
        if (balance >= collateralTokenAmount_) {
            return true;
        }

        uint hookBalance = collateralToken.balanceOf(context_.hook);
        if (hookBalance < collateralTokenAmount_) {
            return false;
        }

        collateralToken.safeTransferFrom(
            context_.hook, address(liquidityOperator), collateralTokenAmount_
        );
        return true;
    }

    /// @notice Align tick to spacing
    function _alignTickToSpacing(int24 tick_, PoolKey memory poolKeyParam_)
        internal
        pure
        returns (int24 alignedTick_)
    {
        int24 tickSpacing = int24(uint24(poolKeyParam_.tickSpacing));
        if (tickSpacing == 0) {
            return tick_;
        }
        int24 remainder = tick_ % tickSpacing;
        if (remainder < 0) {
            remainder += tickSpacing;
        }
        alignedTick_ = tick_ - remainder;
    }

    /// @notice Calculate amount0 and amount1 for liquidity based on current price
    /// @dev This function considers where the current price is in the range
    ///      to correctly calculate both token amounts for two-sided liquidity
    function _getAmountsForLiquidity(
        uint160 sqrtPriceX96_,
        uint160 sqrtPriceAX96_,
        uint160 sqrtPriceBX96_,
        uint128 liquidity_
    ) internal pure returns (uint amount0_, uint amount1_) {
        // Ensure sqrtPriceAX96 < sqrtPriceBX96
        bool swapped = false;
        if (sqrtPriceAX96_ > sqrtPriceBX96_) {
            (sqrtPriceAX96_, sqrtPriceBX96_) = (sqrtPriceBX96_, sqrtPriceAX96_);
            swapped = true;
        }

        // Calculate amounts based on where current price is in the range
        // Require price to be inside range for two-sided liquidity
        if (sqrtPriceX96_ <= sqrtPriceAX96_) {
            // Price below range: revert
            revert PriceOutsideGraduationRange();
        } else if (sqrtPriceX96_ >= sqrtPriceBX96_) {
            // Price above range: revert
            revert PriceOutsideGraduationRange();
        } else {
            // Price inside range: need both tokens (two-sided liquidity)
            amount0_ = _getAmount0ForLiquidityFromSqrtPrices(
                sqrtPriceX96_, sqrtPriceBX96_, liquidity_
            );
            amount1_ = _getAmount1ForLiquidityFromSqrtPrices(
                sqrtPriceAX96_, sqrtPriceX96_, liquidity_
            );
        }
    }

    /// @notice Calculate amount0 for liquidity from sqrt prices
    function _getAmount0ForLiquidityFromSqrtPrices(
        uint160 sqrtPriceAX96_,
        uint160 sqrtPriceBX96_,
        uint128 liquidity_
    ) internal pure returns (uint amount0_) {
        if (sqrtPriceAX96_ > sqrtPriceBX96_) {
            (sqrtPriceAX96_, sqrtPriceBX96_) = (sqrtPriceBX96_, sqrtPriceAX96_);
        }
        unchecked {
            return FullMath.mulDiv(
                uint(liquidity_) << FixedPoint96.RESOLUTION,
                sqrtPriceBX96_ - sqrtPriceAX96_,
                sqrtPriceBX96_
            ) / sqrtPriceAX96_;
        }
    }

    /// @notice Calculate amount1 for liquidity from sqrt prices
    function _getAmount1ForLiquidityFromSqrtPrices(
        uint160 sqrtPriceAX96_,
        uint160 sqrtPriceBX96_,
        uint128 liquidity_
    ) internal pure returns (uint amount1_) {
        if (sqrtPriceAX96_ > sqrtPriceBX96_) {
            (sqrtPriceAX96_, sqrtPriceBX96_) = (sqrtPriceBX96_, sqrtPriceAX96_);
        }
        unchecked {
            return FullMath.mulDiv(
                liquidity_, sqrtPriceBX96_ - sqrtPriceAX96_, FixedPoint96.Q96
            );
        }
    }

    /// @dev Verifies that the caller is an active module.
    /// @param module_ The address of the module.
    function _onlyModule(address module_) internal view {
        if (!orchestrator().isModule(module_)) {
            revert NotActiveModule(module_);
        }
    }
}

