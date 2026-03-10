// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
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
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";

interface VM_IHook_CLMM {
    /// @notice Dynamic state tracking the bonding curve's progress and lifecycle.
    /// @dev    Updated on every swap to track supply, revenue, fees, and milestone progression.
    struct BondingCurveState {
        /// @notice Total amount of curve tokens sold/bought during the bonding curve phase.
        /// @dev    Increases on purchases, decreases on sales. Used to trigger graduation when >= graduationSupply.
        uint totalTokensSold;
        /// @notice Total collateral collected from token purchases.
        /// @dev    Does not decrease on sales (collateral is returned but not deducted from this counter).
        ///         Used for tracking total revenue and calculating reserves.
        uint totalProceeds;
    }

    /// @notice Configuration defining the tick range and price boundaries for the bonding curve.
    /// @dev    Maps the supply-to-price relationship onto Uniswap v4's tick space.
    struct TickGeometryConfig {
        /// @notice Initial tick representing the starting price (typically highest price).
        /// @dev    Corresponds to supply = 0. Used as the initial pool sqrtPriceX96 during initialization.
        ///         Must be aligned with tickSpacing.
        int24 startingTick;
        /// @notice Total tick range spanned by the bonding curve.
        uint24 gamma;
    }

    /// @notice Configuration for protocol fee collection and treasury management.
    /// @dev    Defines fee structure and where collected fees are sent.
    struct FeeConfig {
        /// @notice Protocol fee in basis points (1 bps = 0.01%).
        /// @dev    Applied only on token purchases (collateral -> curve token), not on sales.
        ///         Example: 200 bps = 2% fee on purchases. Fees accumulate in state.feesAccrued.
        uint24 protocolFeeBps;
        /// @notice Address where accumulated protocol fees are sent via collectFees().
        /// @dev    Must be a valid address. Fees are transferred as the collateral token.
        address treasury;
    }

    /// @notice Configuration defining which tokens are used and their role assignment.
    /// @dev    Determines token ordering in the PoolKey and which token represents the curve token vs collateral.
    struct TokenConfig {
        /// @notice Whether the curve token is assigned as token0 (true) or token1 (false) in the pool.
        /// @dev    In Uniswap v4, tokens are sorted by address (token0 < token1).
        ///         This flag indicates the curve token's position in the sorted pair.
        ///         When false (typical), curve token is token1 and collateral is token0.
        bool isToken0;
        /// @notice Address of the collateral token (typically a stablecoin like USDC).
        /// @dev    Users pay this token to buy curve tokens. Must be a valid ERC20 address.
        address collateralToken;
        /// @notice Address of the curve token being sold during the bonding curve phase.
        /// @dev    This is the token distributed by the orchestrator. Users receive this when purchasing.
        address curveToken;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Thrown when pool initialization uses incorrect token addresses or order.
    /// @dev    Reverted in `_beforeInitialize` when:
    ///         - The PoolKey's currency0 and currency1 don't match the configured collateralToken and curveToken
    ///         - Token order doesn't match the expected sorting (currency0 < currency1 by address)
    ///         This ensures pool creation uses the exact tokens configured for the bonding curve.
    error InvalidPoolCurrencies();

    /// @notice Thrown when pool's tickSpacing is incompatible with the configured slug range width.
    /// @dev    Reverted in `_beforeInitialize` when:
    ///         - `slugRangeWidth % tickSpacing != 0`
    ///         This ensures slug boundaries can be aligned to valid ticks, as slugs must be multiples of tickSpacing.
    ///         Example: slugRangeWidth=600 requires tickSpacing to be 1, 2, 3, 5, 10, 12, 15, 20, 30, 60, etc.
    error InvalidTickSpacing();

    /// @notice Thrown when pool initialization uses an initial price that doesn't match the starting tick.
    /// @dev    Reverted in `_beforeInitialize` when:
    ///         - `sqrtPriceX96 != TickMath.getSqrtPriceAtTick(startingTick)`
    ///         This ensures the pool starts at the exact price defined by the bonding curve configuration,
    ///         maintaining price consistency from the first swap.
    error InvalidInitialPrice();

    /// @notice Thrown when a third party attempts to add or remove liquidity during the bonding curve phase.
    /// @dev    Reverted in `_beforeAddLiquidity` and `_beforeRemoveLiquidity` when:
    ///         - `hasGraduated == false` (still in curve phase) AND
    ///         - `msg.sender != orchestrator()` AND `msg.sender != address(this)`
    ///         This prevents third parties from interfering with the bonding curve mechanics.
    ///         After graduation, third parties are allowed to provide liquidity normally.
    error LiquidityRestrictedDuringCurvePhase();

    /// @notice Thrown when the authorized liquidity manager is already set.
    /// @dev    Reverted in `setAuthorizedLiquidityManager` when:
    ///         - `authorizedLiquidityManager != address(0)`
    error AuthorizedLiquidityManagerAlreadySet();

    /// @notice Thrown when a purchase receives fewer tokens than the minimum specified.
    /// @dev    Reverted in `_afterSwap` when:
    ///         - Purchase direction (`zeroForOne == true`) AND
    ///         - `tokensReceived < minTokensOut` (from hookData)
    ///         Per Appendix G: slippage guards protect users from excessive price impact.
    /// @param  tokensReceived Actual tokens received from swap
    /// @param  minTokensOut Minimum tokens required (from user's slippage tolerance)
    error InsufficientTokensOut(uint tokensReceived, uint minTokensOut);

    /// @notice Thrown when a sale receives less collateral than the minimum specified.
    /// @dev    Reverted in `_afterSwap` when:
    ///         - Sale direction (`zeroForOne == false`) AND
    ///         - `collateralReceived < minCollateralOut` (from hookData)
    ///         Per Appendix G: slippage guards protect users from excessive price impact.
    /// @param  collateralReceived Actual collateral received from swap
    /// @param  minCollateralOut Minimum collateral required (from user's slippage tolerance)
    error InsufficientCollateralOut(
        uint collateralReceived, uint minCollateralOut
    );

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a user purchases curve tokens with collateral.
    /// @dev    Triggered in `_beforeSwap` or `_afterSwap` when detecting a buy swap (collateral -> curve token).
    ///         Used for tracking sales progress, milestone calculations, and off-chain analytics.
    /// @param  buyer The address purchasing tokens
    /// @param  tokensMinted The amount of curve tokens minted/received
    /// @param  collateralPaid The amount of collateral token spent
    /// @param  price The effective price paid (collateralPaid / tokensMinted)
    event TokensPurchased(
        address indexed buyer,
        uint tokensMinted,
        uint collateralPaid,
        uint price
    );

    /// @notice Emitted when a user sells curve tokens back for collateral.
    /// @dev    Triggered in `_beforeSwap` or `_afterSwap` when detecting a sell swap (curve token -> collateral).
    ///         Used for tracking redemption activity, supply changes, and recycling liquidity back to lower slugs.
    /// @param  seller The address selling tokens
    /// @param  tokensBurned The amount of curve tokens burned/sold
    /// @param  collateralReceived The amount of collateral token received
    /// @param  price The effective redemption price (collateralReceived / tokensBurned)
    event TokensSold(
        address indexed seller,
        uint tokensBurned,
        uint collateralReceived,
        uint price
    );

    /// @notice Emitted when the bonding curve phase ends and tokens graduate to a standard AMM.
    /// @dev    Triggered when `totalTokensSold >= graduationSupply` in the graduation mechanism.
    ///         All curve slugs are removed, and the pool transitions to standard Uniswap v4 operation.
    ///         This is a one-time event marking the end of the bonding curve phase.
    /// @param  finalSupply Total tokens sold at graduation
    /// @param  remainingReserves Collateral remaining in the system after slug removal
    /// @param  remainingTokens Curve tokens remaining (if any, typically burned)
    event TokenGraduated(
        uint finalSupply, uint remainingReserves, uint remainingTokens
    );

    //--------------------------------------------------------------------------
    // View Functions

    /// @notice Get tick geometry configuration
    /// @return startingTick_ Starting tick (initial price)
    /// @return gamma_ Total tick range
    function tickGeometryConfig()
        external
        view
        returns (int24 startingTick_, uint24 gamma_);

    /// @notice Get the bonding curve state (for modules)
    /// @return state_ The bonding curve state
    function getState() external view returns (BondingCurveState memory state_);

    /// @notice Returns whether the bonding curve has graduated
    /// @return hasGraduated_ Whether graduation has occurred
    function hasGraduated() external view returns (bool hasGraduated_);

    /// @notice Get the token configuration (for modules)
    /// @return tokenConfig_ The token configuration
    function getTokenConfig()
        external
        view
        returns (TokenConfig memory tokenConfig_);

    /// @notice Get the pool key (for modules)
    /// @return poolKey_ The pool key
    function getPoolKey() external view returns (PoolKey memory poolKey_);

    /// @notice Get slug coverage manager (for modules)
    /// @return slugCoverageManager_ The slug coverage manager
    function slugCoverageManager()
        external
        view
        returns (PR_ISlugCoverageManager slugCoverageManager_);

    /// @notice Get graduation range manager (for modules)
    /// @return graduationRangeManager_ The graduation range manager
    function graduationRangeManager()
        external
        view
        returns (PR_IGraduationRangeManager graduationRangeManager_);

    /// @notice Get pool manager (for modules)
    /// @return poolManager_ The pool manager
    function poolManager() external view returns (IPoolManager poolManager_);
}
