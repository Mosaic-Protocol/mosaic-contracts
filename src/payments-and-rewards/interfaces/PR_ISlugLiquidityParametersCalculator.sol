// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

/**
 * @title   Mosaic Slug Liquidity Parameters Calculator Interface
 *
 * @notice  This interface defines the interface for calculating slug liquidity parameters with tapering.
 *
 * @dev     This is the base interface that all liquidity parameters calculator implementations must follow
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
interface PR_ISlugLiquidityParametersCalculator is CP_IModule {
    /// @notice Calculate liquidity for single-sided position (curve token or collateral token)
    /// @dev Determines which token to use based on ahead/behind logic
    /// @param lower_ Lower tick bound
    /// @param upper_ Upper tick bound
    /// @param curveTokenAmount_ Amount of curve tokens
    /// @param collateralTokenAmount_ Amount of collateral tokens
    /// @param isToken0_ Whether curve token is token0
    /// @return calculatedLiquidity_ Calculated liquidity amount
    function calculateLiquidity(
        int24 lower_,
        int24 upper_,
        uint curveTokenAmount_,
        uint collateralTokenAmount_,
        bool isToken0_
    ) external pure returns (uint128 calculatedLiquidity_);
}

