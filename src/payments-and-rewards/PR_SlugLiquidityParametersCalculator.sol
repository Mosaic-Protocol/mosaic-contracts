// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    PR_ISlugLiquidityParametersCalculator
} from "@pr/interfaces/PR_ISlugLiquidityParametersCalculator.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

// External Libraries
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {
    LiquidityAmounts
} from "v4-periphery/src/libraries/LiquidityAmounts.sol";

/**
 * @title   Mosaic Slug Liquidity Parameters Calculator
 *
 * @notice  This module calculates the liquidity parameters for a single-sided position (curve token or collateral token).
 *
 * @dev     Extracted from SlugLiquidityCalculator_v1 to reduce contract size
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
contract PR_SlugLiquidityParametersCalculator is
    PR_ISlugLiquidityParametersCalculator,
    CP_Module
{
    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId
                == type(PR_ISlugLiquidityParametersCalculator).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory /* configData */
    ) external override(CP_IModule, CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    //--------------------------------------------------------------------------
    // Public View Functions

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
    ) external pure returns (uint128 calculatedLiquidity_) {
        uint160 sqrtPriceAX96 = TickMath.getSqrtPriceAtTick(lower_);
        uint160 sqrtPriceBX96 = TickMath.getSqrtPriceAtTick(upper_);

        if (curveTokenAmount_ > 0) {
            if (isToken0_) {
                calculatedLiquidity_ = LiquidityAmounts.getLiquidityForAmount0(
                    sqrtPriceAX96, sqrtPriceBX96, curveTokenAmount_
                );
            } else {
                calculatedLiquidity_ = LiquidityAmounts.getLiquidityForAmount1(
                    sqrtPriceAX96, sqrtPriceBX96, curveTokenAmount_
                );
            }
        } else {
            // If curve token is token0, collateral is token1 (and vice versa)
            if (isToken0_) {
                // Collateral is token1
                calculatedLiquidity_ = LiquidityAmounts.getLiquidityForAmount1(
                    sqrtPriceAX96, sqrtPriceBX96, collateralTokenAmount_
                );
            } else {
                // Collateral is token0
                calculatedLiquidity_ = LiquidityAmounts.getLiquidityForAmount0(
                    sqrtPriceAX96, sqrtPriceBX96, collateralTokenAmount_
                );
            }
        }
    }
}

