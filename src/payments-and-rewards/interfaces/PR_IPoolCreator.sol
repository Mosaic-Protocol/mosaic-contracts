// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

/**
 * @title   Mosaic Pool Creator Interface
 *
 * @notice  Interface for pool creation functionality that can be used
 *          as a dependency by funding managers.
 *
 * @dev     This interface defines the contract for creating pools
 *          with different DEX implementations (Uniswap, Ramses, etc.).
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface PR_IPoolCreator {
    // ========================================================================
    // Errors

    /// @notice Insufficient collateral token balance for the operation.
    error LM_PoolCreator__InsufficientCollateralBalance();

    /// @notice Insufficient issuance token balance for the operation.
    error LM_PoolCreator__InsufficientIssuanceBalance();

    // ========================================================================
    // Events

    // ------------------------------------------------------------------------
    // Operation Events

    /// @notice Emitted when a pool is created.
    /// @param poolAddress_ The address of the created pool.
    /// @param collateralAmount_ The amount of collateral tokens added to the pool.
    /// @param issuanceAmount_ The amount of issuance tokens added to the pool.
    /// @param liquidity_ The amount of liquidity tokens minted.
    event PoolCreated(
        address indexed poolAddress_,
        uint collateralAmount_,
        uint issuanceAmount_,
        uint liquidity_
    );

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Pool Creation Functions

    /// @notice Creates a pool with the provided collateral and issuance token amounts.
    /// @dev Creates and initializes a pool, then adds liquidity to it.
    /// @param collateralToken_ The address of the collateral token.
    /// @param issuanceToken_ The address of the issuance token.
    /// @param collateralAmount_ The amount of collateral tokens to add to the pool.
    /// @param issuanceAmount_ The amount of issuance tokens to add to the pool.
    /// @param sqrtPriceX96_ The initial sqrt price of the pool.
    /// @return poolAddress_ The address of the created pool.
    /// @return liquidity_ The amount of liquidity tokens minted.
    /// @return amount0_ The actual amount of token0 added.
    /// @return amount1_ The actual amount of token1 added.
    function createPool(
        address collateralToken_,
        address issuanceToken_,
        uint collateralAmount_,
        uint issuanceAmount_,
        uint160 sqrtPriceX96_
    )
        external
        returns (
            address poolAddress_,
            uint128 liquidity_,
            uint amount0_,
            uint amount1_
        );
}
