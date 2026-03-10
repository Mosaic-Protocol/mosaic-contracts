// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {BeforeSwapDelta} from "v4-core/types/BeforeSwapDelta.sol";
import {IERC20} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {SwapParams} from "v4-core/types/PoolOperation.sol";
import {BaseHook} from "v4-periphery/src/utils/BaseHook.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {VM_Hook_Base} from "@vm/VM_Hook_Base.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {SafeCast} from "v4-core/libraries/SafeCast.sol";
import {toBeforeSwapDelta} from "v4-core/types/BeforeSwapDelta.sol";

// Import context structs from PR_ISlugCoverageManager
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";

/// @title VM_Hook_CLMM
/// @notice Bonding curve via Uniswap v4 CLMM hooks. See docs/VM_Hook_CLMM.md.

contract VM_Hook_CLMM is
    VM_IVaultManager,
    VM_Hook_Base,
    B_DependencyReceiver,
    CP_Module,
    VM_IHook_CLMM
{
    /// @notice Safe ERC20 helpers for secure token transfers.
    using SafeERC20 for IERC20;
    using PoolIdLibrary for PoolKey;
    //--------------------------------------------------------------------------
    // Storage

    /// @notice Indicates whether the bonding curve has finished (graduation reached) and this manager should stop curve logic.
    /// @dev    After true, swaps should no longer rely on curve slugs; follow the graduation process (e.g., migrate to standard AMM).
    bool public hasGraduated;

    /// @notice Helper module: SlugCoverageManager for managing slug creation and coverage.
    /// @dev    Set via DependencyReceiver.
    PR_ISlugCoverageManager public slugCoverageManager;

    /// @notice Helper module: GraduationRangeManager for managing graduation liquidity range creation.
    /// @dev    Set via DependencyReceiver.
    PR_IGraduationRangeManager public graduationRangeManager;

    /// @notice External contract: Uniswap v4 PoolManager used for swaps and reading pool state (e.g., current tick via state libs).
    IPoolManager public poolManager;

    /// @notice The PoolKey for the Uniswap V4 pool managed by this hook.
    /// @dev    Stored when pool is initialized in _beforeInitialize. Required for PositionManager operations.
    PoolKey public poolKey;

    /// @notice Address authorized to add/remove liquidity during the bonding curve phase.
    /// @dev    During curve phase (hasGraduated == false), only this address or the contract itself can manage liquidity.
    ///         After graduation, anyone can provide liquidity (standard AMM behavior).
    address public authorizedLiquidityManager;

    /// @notice The orchestrator's token that this Funding Manager sells/buys on the bonding curve.
    /// @dev    This is the "curve token" being distributed during the bonding curve phase.
    ///         All liquidity positioning for sales is single-sided in this token (paired against collateral).
    IERC20 private _token;

    /// @notice Global dynamic state for the bonding curve lifecycle (supply sold, fees, milestones, etc.).
    /// @dev    Fields are defined in base/interface; used here to track live progress and trigger rebalancing/graduation.
    BondingCurveState public state;

    /// @notice Configuration: Tick range and price boundaries for the bonding curve.
    TickGeometryConfig public tickGeometryConfig;

    /// @notice Configuration: Protocol fee collection and treasury management.
    /// @dev    Optimized: uint24+address = 23 bytes, fits in 1 slot.
    FeeConfig public feeConfig;

    /// @notice Configuration: Token role assignment and addresses.
    TokenConfig public tokenConfig;

    /// modifiers -------------------------------------------------------------

    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId_ == type(VM_IVaultManager).interfaceId
            || interfaceId_ == type(VM_IHook_Base).interfaceId
            || interfaceId_ == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    /// @inheritdoc B_DependencyReceiver
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds, uint8 writeIndex)
    {
        (interfaceIds, writeIndex) =
            super._getDependencyInterfaceIds(extraSize_ + 2);
        interfaceIds[writeIndex] = type(PR_ISlugCoverageManager).interfaceId;
        writeIndex++;
        interfaceIds[writeIndex] = type(PR_IGraduationRangeManager).interfaceId;
        writeIndex++;
    }

    /// @inheritdoc B_DependencyReceiver
    function _supplyDependencies(address[] memory dependencies_)
        internal
        virtual
        override
        returns (uint8 readIndex)
    {
        readIndex = super._supplyDependencies(dependencies_);
        slugCoverageManager = PR_ISlugCoverageManager(dependencies_[readIndex]);
        readIndex++;
        graduationRangeManager =
            PR_IGraduationRangeManager(dependencies_[readIndex]);
        readIndex++;

        token().forceApprove(address(slugCoverageManager), type(uint).max);
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @notice Ensures that only authorized addresses can manage liquidity during the bonding curve phase.
    /// @dev    During curve phase (hasGraduated == false), only the contract itself or authorizedLiquidityManager
    ///         can add/remove liquidity. After graduation, anyone can manage liquidity.
    modifier onlyAuthorizedLiquidityManagerDuringCurvePhase(address sender) {
        _requireAuthorizedLiquidityManagerDuringCurvePhase(sender);
        _;
    }

    using PoolIdLibrary for PoolKey;

    //--------------------------------------------------------------------------
    // Init Function

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
        (_token, poolManager, tickGeometryConfig, feeConfig, tokenConfig) =
            abi.decode(
                configData,
                (IERC20, IPoolManager, TickGeometryConfig, FeeConfig, TokenConfig)
            );
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc VM_IVaultManager
    /// @notice Transfer raw curve tokens under orchestrator control (outside of CLMM positions).
    /// @dev    Used for administrative payouts or movements not going through swaps/liquidity.
    /// @param  to_ Address to receive the tokens
    /// @param  amount_ Amount of tokens to transfer
    function transferOrchestratorToken(address to_, uint amount_)
        external
        onlyPaymentClient
        validAddress(to_)
    {
        token().safeTransfer(to_, amount_);

        emit TransferOrchestratorToken(to_, amount_);
    }

    /// @notice Set the address authorized to manage liquidity during the bonding curve phase.
    /// @dev    During curve phase, only this address or the contract itself can add/remove liquidity.
    ///         After graduation, anyone can manage liquidity (standard AMM behavior).
    /// @param  manager_ Address to authorize for liquidity management. Can be address(0) to disable.
    function setAuthorizedLiquidityManager(address manager_) external {
        if (authorizedLiquidityManager != address(0)) {
            revert AuthorizedLiquidityManagerAlreadySet();
        }
        authorizedLiquidityManager = manager_;
    }

    /// @notice Seed initial liquidity slugs according to Appendix C seeding policy.
    /// @dev    Builds context and calls slugCoverageManager.initialSeed directly.
    ///         Validations are performed inside SlugCoverageManager.initialSeed.
    ///         Requires contract to have sufficient curve token balance and authorized manager must call this.
    function seedInitialSlugs() external {
        // Build context and seed (validations are done inside initialSeed)
        slugCoverageManager.initialSeed(
            PR_ISlugCoverageManager.InitialSeedContext({
                isToken0: tokenConfig.isToken0,
                startingTick: tickGeometryConfig.startingTick,
                curveToken: tokenConfig.curveToken,
                gamma: tickGeometryConfig.gamma
            })
        );
    }

    //--------------------------------------------------------------------------
    // Public View Functions
    /// @notice Returns the curve token ERC20 handled by this funding manager (sold/bought during curve phase).
    function token() public view override returns (IERC20 token_) {
        return _token;
    }

    /// @inheritdoc VM_IHook_Base
    function treasury() external view returns (address treasury_) {
        return feeConfig.treasury;
    }

    /// @notice Get the bonding curve state (for modules)
    /// @return state_ The bonding curve state
    function getState()
        external
        view
        returns (BondingCurveState memory state_)
    {
        return state;
    }

    /// @notice Get the token configuration (for modules)
    /// @return tokenConfig_ The token configuration
    function getTokenConfig()
        external
        view
        returns (TokenConfig memory tokenConfig_)
    {
        return tokenConfig;
    }

    /// @notice Get the pool key (for modules)
    /// @return poolKey_ The pool key
    function getPoolKey() external view returns (PoolKey memory poolKey_) {
        return poolKey;
    }

    //--------------------------------------------------------------------------
    // Internal Hook Functions

    function _beforeInitialize(
        address,
        PoolKey calldata key,
        uint160 sqrtPriceX96
    ) internal override returns (bytes4) {
        // Validate currencies match config
        address currency0Addr = Currency.unwrap(key.currency0);
        address currency1Addr = Currency.unwrap(key.currency1);

        // Access tokenConfig fields (public struct returns tuple)
        address collateral = tokenConfig.collateralToken;
        address curve = tokenConfig.curveToken;

        // PoolKey always has currency0 < currency1 (sorted by address)
        (address expectedToken0, address expectedToken1) =
            collateral < curve ? (collateral, curve) : (curve, collateral);

        if (currency0Addr != expectedToken0 || currency1Addr != expectedToken1)
        {
            revert InvalidPoolCurrencies();
        }

        // Validate tickSpacing is a divisor of slugRangeWidth
        // slugRangeWidth must be a multiple of tickSpacing
        // Convert int24 to uint24 for comparison (tickSpacing is always positive)
        if (address(slugCoverageManager) != address(0)) {
            PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
                slugCoverageManager.rebalancingConfig();
            if (rebalCfg.slugRangeWidth % uint24(key.tickSpacing) != 0) {
                revert InvalidTickSpacing();
            }
        }

        // Validate sqrtPriceX96 matches startingTick
        uint160 expectedSqrtPriceX96 =
            TickMath.getSqrtPriceAtTick(tickGeometryConfig.startingTick);
        if (sqrtPriceX96 != expectedSqrtPriceX96) {
            revert InvalidInitialPrice();
        }

        // Store PoolKey for use in PositionManager operations
        poolKey = key;

        return BaseHook.beforeInitialize.selector;
    }

    function _beforeSwap(
        address,
        PoolKey calldata,
        SwapParams calldata params,
        bytes calldata
    ) internal view override returns (bytes4, BeforeSwapDelta, uint24) {
        // TODO: create a module to work on the fees logic
        bool isBuy = tokenConfig.isToken0 != params.zeroForOne;
        // Collect fees from collateral token (input) when purchasing curve token
        // Following SimpleFeeHook pattern: calculate fee on input, return specifiedDelta
        // The wrapper will perform take() and transfer to treasury
        if (
            isBuy && feeConfig.protocolFeeBps > 0
                && feeConfig.treasury != address(0)
        ) {
            // Calculate fee based on input amount
            // amountSpecified is negative when it's input (exact input)
            uint inputAmount = params.amountSpecified < 0
                ? uint(-params.amountSpecified)
                : uint(params.amountSpecified);

            // CRITICAL: Limit inputAmount to prevent overflow in fee calculation
            // Max value that guarantees safe conversion to int128 for fee
            uint maxSafeInput = uint(int(type(int128).max)) * 10_000
                / uint(feeConfig.protocolFeeBps);
            if (inputAmount > maxSafeInput) {
                inputAmount = maxSafeInput;
            }

            uint feeAmount =
                (inputAmount * uint(feeConfig.protocolFeeBps)) / 10_000;

            if (feeAmount > 0 && feeAmount < 1e24) {
                // CRITICAL: For large swaps, skip fee collection entirely
                // The PoolManager won't have sufficient balance to handle such large fees
                // Limit to 1e24 (reasonable maximum for most token scenarios)

                // Now safe to convert - feeAmount is guaranteed to fit in int128
                return (
                    BaseHook.beforeSwap.selector,
                    toBeforeSwapDelta(
                        // casting to 'int128'/'int256' is safe because feeAmount is bounded by maxSafeInput and feeAmount < 1e24
                        // forge-lint: disable-next-line(unsafe-typecast)
                        int128(int(feeAmount)), // specified delta (INPUT/collateral token)
                        0 // unspecified delta (OUTPUT/curve token)
                    ),
                    0
                );
            }
        }

        return (BaseHook.beforeSwap.selector, toBeforeSwapDelta(0, 0), 0);
    }

    function _afterSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData_
    ) internal override returns (bytes4, int128) {
        if (!hasGraduated) {
            bool isPurchase = tokenConfig.isToken0 != params.zeroForOne;

            // Handle purchase/sale accounting
            if (isPurchase) {
                // Handle purchase accounting (this updates state.totalTokensSold)
                _handlePurchase(sender, delta, hookData_);

                // Note: Fee collection is done in beforeSwap following SimpleFeeHook pattern
                // Fees are collected from collateral token (input) during beforeSwap via wrapper
            } else {
                // Handle sale
                _handleSale(sender, delta, hookData_);
            }

            // Check for graduation
            _checkAndHandleGraduation();

            if (key.tickSpacing != 0 && !hasGraduated) {
                _maintainProactiveCoverage();
            }
        }

        // Return 0 - no delta modification needed
        // Fee collection is done in beforeSwap
        return (BaseHook.afterSwap.selector, 0);
    }

    function _beforeAddLiquidity(
        address sender,
        PoolKey calldata, /* key */
        ModifyLiquidityParams calldata,
        bytes calldata
    )
        internal
        view
        override
        onlyAuthorizedLiquidityManagerDuringCurvePhase(sender)
        returns (bytes4)
    {
        return BaseHook.beforeAddLiquidity.selector;
    }

    function _beforeRemoveLiquidity(
        address sender,
        PoolKey calldata, /* key */
        ModifyLiquidityParams calldata,
        bytes calldata
    )
        internal
        view
        override
        onlyAuthorizedLiquidityManagerDuringCurvePhase(sender)
        returns (bytes4)
    {
        return BaseHook.beforeRemoveLiquidity.selector;
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice Handle purchase accounting (update state)
    /// @dev    Fees are collected via wrapper's poolManager.take() during beforeSwap
    function _handlePurchase(
        address sender,
        BalanceDelta delta,
        bytes calldata hookData_
    ) internal {
        int128 amount0Delta = delta.amount0();
        int128 amount1Delta = delta.amount1();
        int128 curveTokenDelta =
            tokenConfig.isToken0 ? amount0Delta : amount1Delta;

        if (curveTokenDelta <= 0) {
            return;
        }

        // Slippage check
        // casting to 'uint128' is safe because curveTokenDelta is positive (we return when curveTokenDelta <= 0)
        // forge-lint: disable-next-line(unsafe-typecast)
        uint tokensBought = uint128(curveTokenDelta);
        if (hookData_.length >= 32) {
            uint minTokensOut = abi.decode(hookData_, (uint));
            if (tokensBought < minTokensOut) {
                revert InsufficientTokensOut(tokensBought, minTokensOut);
            }
        }

        int128 collateralDelta =
            tokenConfig.isToken0 ? amount1Delta : amount0Delta;
        uint collateralPaid =
        // casting to 'uint128' is safe because -collateralDelta is positive when collateralDelta < 0
        // forge-lint: disable-next-line(unsafe-typecast)
        collateralDelta < 0 ? uint128(-collateralDelta) : 0;

        uint price = collateralPaid > 0 && tokensBought > 0
            ? (collateralPaid * 1e18) / tokensBought
            : 0;
        emit TokensPurchased(sender, tokensBought, collateralPaid, price);

        // Update state
        state.totalTokensSold += tokensBought;

        if (collateralPaid > 0) {
            state.totalProceeds += SafeCast.toUint128(collateralPaid);
        }
    }

    /// @notice Handle sale swap accounting
    /// @dev    Handles accounting for token sales, including slippage checks and state updates
    function _handleSale(
        address sender,
        BalanceDelta delta,
        bytes calldata hookData_
    ) internal {
        int128 amount0Delta = delta.amount0();
        int128 amount1Delta = delta.amount1();
        int128 curveTokenDelta =
            tokenConfig.isToken0 ? amount0Delta : amount1Delta;
        if (curveTokenDelta >= 0) return;

        // casting to 'uint128' is safe because -curveTokenDelta is positive when curveTokenDelta < 0
        // forge-lint: disable-next-line(unsafe-typecast)
        uint tokensSold = uint128(-curveTokenDelta);
        int128 collateralDelta =
            tokenConfig.isToken0 ? amount1Delta : amount0Delta;
        uint collateralReceived =
        // casting to 'uint128' is safe because collateralDelta is positive when collateralDelta > 0
        // forge-lint: disable-next-line(unsafe-typecast)
        collateralDelta > 0 ? uint128(collateralDelta) : 0;

        // Check slippage if provided in hookData_
        if (hookData_.length >= 32) {
            uint minCollateralOut = abi.decode(hookData_, (uint));
            if (collateralReceived < minCollateralOut) {
                revert InsufficientCollateralOut(
                    collateralReceived, minCollateralOut
                );
            }
        }

        uint price = collateralReceived > 0 && tokensSold > 0
            ? (collateralReceived * 1e18) / tokensSold
            : 0;
        emit TokensSold(sender, tokensSold, collateralReceived, price);

        // Update state
        if (state.totalTokensSold >= tokensSold) {
            state.totalTokensSold -= tokensSold;
        } else {
            state.totalTokensSold = 0;
        }

        // Note: Fees are collected during swaps via wrapper, not accumulated here
    }

    /// @notice Check for graduation and handle it
    function _checkAndHandleGraduation() internal {
        if (address(graduationRangeManager) == address(0)) {
            return;
        }

        PR_IGraduationRangeManager.GraduationContext memory context =
            PR_IGraduationRangeManager.GraduationContext({
                hook: address(this),
                totalTokensSold: state.totalTokensSold,
                totalProceeds: state.totalProceeds,
                tokenConfig: PR_IGraduationRangeManager.TokenConfig({
                    isToken0: tokenConfig.isToken0,
                    collateralToken: tokenConfig.collateralToken,
                    curveToken: tokenConfig.curveToken
                }),
                poolKey: poolKey,
                poolManager: poolManager
            });

        PR_IGraduationRangeManager.GraduationCheckResult memory result =
            graduationRangeManager.checkAndHandleGraduation(context);

        if (result.graduated) {
            hasGraduated = true;

            // Emit graduation event per Appendix K and DEV_PLAN Section 5
            emit TokenGraduated(
                state.totalTokensSold,
                result.remainingReserves,
                result.remainingTokens
            );
        }
    }

    /// @notice Maintain proactive coverage
    function _maintainProactiveCoverage() internal {
        if (address(slugCoverageManager) == address(0)) {
            return;
        }

        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            slugCoverageManager.rebalancingConfig();

        slugCoverageManager.maintainProactiveCoverage(
            PR_ISlugCoverageManager.ProactiveCoverageContext({
                curveToken: tokenConfig.curveToken,
                poolKey: poolKey,
                poolManager: poolManager,
                startingTick: tickGeometryConfig.startingTick,
                gamma: tickGeometryConfig.gamma
            }),
            false
        );
    }

    /// @notice Reverts if sender is not allowed to manage liquidity during curve phase.
    /// @dev    Used by onlyAuthorizedLiquidityManagerDuringCurvePhase; split out for unit testing.
    function _requireAuthorizedLiquidityManagerDuringCurvePhase(address sender)
        internal
        view
    {
        if (!hasGraduated) {
            if (sender != address(this) && sender != authorizedLiquidityManager)
            {
                revert LiquidityRestrictedDuringCurvePhase();
            }
        }
    }
}
