// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Internal Dependencies
import {PR_PoolCreator} from "./PR_PoolCreator.sol";
import {PR_UniswapV3PoolCreator} from "@pr/PR_UniswapV3PoolCreator.sol";

/**
 * @title   Mosaic Pool Creator with Uniswap Integration
 *
 * @notice  Pool creator that integrates with Uniswap V3 for pool creation
 *          and liquidity provision.
 *
 * @dev     Extends {PR_PoolCreator} and implements Uniswap V3 specific
 *          pool creation functionality.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract PR_PoolCreatorUniswap is PR_PoolCreator {
    /// @inheritdoc PR_PoolCreator
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(PR_PoolCreator)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    // ========================================================================
    // Initialization Functions

    /// @notice Initializes the Pool Creator with Uniswap config.
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata_,
        bytes memory configData_
    ) external virtual override initializer {
        __PoolCreatorInit(orchestrator_, metadata_, configData_);
    }

    // ========================================================================
    // Internal Functions

    // ------------------------------------------------------------------------
    // Pool Creation Functions

    /// @inheritdoc PR_PoolCreator
    function createPoolAndAddLiquidity(
        address token0_,
        address token1_,
        uint amount0Desired_,
        uint amount1Desired_,
        uint160 sqrtPriceX96_
    )
        internal
        override
        returns (
            address poolAddress,
            uint128 liquidity,
            uint amount0,
            uint amount1
        )
    {
        return PR_UniswapV3PoolCreator.createPoolAndAddLiquidity(
            _positionManager,
            token0_,
            token1_,
            amount0Desired_,
            amount1Desired_,
            sqrtPriceX96_
        );
    }
}
