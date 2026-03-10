// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

// External Interfaces
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

// External Dependencies
import {PoolKey} from "v4-core/types/PoolKey.sol";

/**
 * @title   Mosaic Graduation Range Manager Interface
 *
 * @notice  This interface defines the functions for managing the graduation range for the pool.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.0.0
 *
 * @custom:mosaic-standard-version    v0.1.0
 *
 * @author  Mosaic
 */
interface PR_IGraduationRangeManager is CP_IModule {
    // ========================================================================
    // Errors

    /// @notice Error thrown when price is outside the graduation range
    error PriceOutsideGraduationRange();

    /// @notice Error thrown when the caller is not an active module
    error NotActiveModule(address module_);

    // ========================================================================
    // Structs

    /// @notice Token configuration struct
    /// @param isToken0 Whether the curve token is token0
    /// @param collateralToken The address of the collateral token
    /// @param curveToken The address of the curve token
    struct TokenConfig {
        bool isToken0;
        address collateralToken;
        address curveToken;
    }

    /// @notice Configuration for graduation behavior (stored at init).
    /// @param targetTokenSells Supply threshold that triggers graduation (totalTokensSold >= this triggers graduation).
    /// @param targetPrice Target price that triggers graduation
    struct GraduationConfig {
        uint targetTokenSells;
        uint targetPrice;
    }

    /// @notice Context struct for graduation range operations
    /// @dev    Contains all necessary data for GraduationRangeManager to operate without direct hook access.
    ///         The supply threshold that triggers graduation is configured and stored inside the module.
    /// @param hook The address of the hook contract
    /// @param totalTokensSold The total tokens sold from bonding curve state
    /// @param totalProceeds The total proceeds from bonding curve state
    /// @param tokenConfig The token configuration
    /// @param poolKey The pool key for the Uniswap V4 pool
    /// @param poolManager The pool manager instance for reading pool state
    struct GraduationContext {
        address hook;
        uint totalTokensSold;
        uint totalProceeds;
        TokenConfig tokenConfig;
        PoolKey poolKey;
        IPoolManager poolManager;
    }

    /// @notice Returns the graduation configuration (targetTokenSells and targetPrice).
    /// @return config_ The stored graduation config.
    function graduationConfig()
        external
        view
        returns (GraduationConfig memory config_);

    /// @notice Struct to return graduation check results
    /// @param graduated Whether the pool has graduated
    /// @param remainingReserves The remaining reserves of the pool
    /// @param remainingTokens The remaining tokens of the pool
    struct GraduationCheckResult {
        bool graduated;
        uint remainingReserves;
        uint remainingTokens;
    }

    /// @notice Struct to hold graduation range ticks and prices
    /// @param rangeLower The lower tick of the graduation range
    /// @param rangeUpper The upper tick of the graduation range
    /// @param sqrtPriceLowerX96 The sqrt price of the lower tick
    /// @param sqrtPriceUpperX96 The sqrt price of the upper tick
    /// @param sqrtPriceAtGraduationX96 The sqrt price at graduation
    struct GraduationTicksAndPrices {
        int24 rangeLower;
        int24 rangeUpper;
        uint160 sqrtPriceLowerX96;
        uint160 sqrtPriceUpperX96;
        uint160 sqrtPriceAtGraduationX96;
    }

    /// @notice Struct to hold graduation liquidity values
    /// @param liquidity The liquidity of the graduation range
    /// @param usedCurveTokens The amount of curve tokens used
    /// @param usedCollateral The amount of collateral used
    struct GraduationLiquidityValues {
        uint128 liquidity;
        uint usedCurveTokens;
        uint usedCollateral;
    }

    // ========================================================================
    // Public Mutating Functions

    /// @notice Check if graduation threshold is reached and handle it
    /// @param context_ Graduation context containing all necessary data
    /// @return result_ Struct containing graduation status and remaining amounts
    function checkAndHandleGraduation(GraduationContext memory context_)
        external
        returns (GraduationCheckResult memory result_);

    // ========================================================================
    // Public Getter Functions

    /// @notice Returns the tokenId of the graduation range position
    /// @return tokenId_ The tokenId of the graduation range (0 if not created)
    function graduationRangeTokenId() external view returns (uint tokenId_);

    /// @notice Returns the lower tick of the graduation range
    /// @return lower_ The lower tick of the graduation range (0 if not created)
    function graduationRangeLower() external view returns (int24 lower_);

    /// @notice Returns the upper tick of the graduation range
    /// @return upper_ The upper tick of the graduation range (0 if not created)
    function graduationRangeUpper() external view returns (int24 upper_);
}

