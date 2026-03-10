// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Interfaces
import {PR_IPoolCreator} from "./interfaces/PR_IPoolCreator.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";

/**
 * @title   Mosaic Pool Creator Base
 *
 * @notice  Base contract for pool creation functionality that can be used
 *          as a dependency by funding managers.
 *
 * @dev     This contract provides the base functionality for creating pools
 *          with different DEX implementations. Specific implementations
 *          (Uniswap, Ramses, etc.) should inherit from this contract and
 *          implement the `createPoolAndAddLiquidity` method.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
abstract contract PR_PoolCreator is
    PR_IPoolCreator,
    CP_Module,
    B_DependencyReceiver
{
    using SafeERC20 for IERC20;

    // ========================================================================
    // Storage

    // ------------------------------------------------------------------------
    // State Variables

    /// @notice Pool configuration - position manager address.
    address internal _positionManager;

    // ------------------------------------------------------------------------
    // Storage Gap

    /// @dev Storage gap for future upgrades.
    uint[50] private __gap;

    // ========================================================================
    // Initialization Functions

    /// @notice Initializes the Pool Creator.
    /// @dev Only callable during the initialization.
    /// @param orchestrator_ The orchestrator contract.
    /// @param metadata_ The metadata of the module.
    /// @param configData_ The configuration data of the module.
    function __PoolCreatorInit(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata_,
        bytes memory configData_
    ) internal {
        __Module_init(orchestrator_, metadata_);

        address positionManager_ = abi.decode(configData_, (address));

        if (positionManager_ == address(0)) {
            revert Module__InvalidAddress();
        }

        _positionManager = positionManager_;
    }

    // ========================================================================
    // Introspection

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(PR_IPoolCreator).interfaceId
            || interfaceId == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId);
    }

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Pool Creation Functions

    /// @inheritdoc PR_IPoolCreator
    function createPool(
        address collateralToken_,
        address issuanceToken_,
        uint collateralAmount_,
        uint issuanceAmount_,
        uint160 sqrtPriceX96_
    )
        external
        virtual
        override
        returns (
            address poolAddress_,
            uint128 liquidity_,
            uint amount0_,
            uint amount1_
        )
    {
        _validateBalances(
            IERC20(collateralToken_),
            IERC20(issuanceToken_),
            collateralAmount_,
            issuanceAmount_
        );

        (address token0, address token1, uint amount0, uint amount1) = _getTokenOrderingAndAmounts(
            collateralToken_, issuanceToken_, collateralAmount_, issuanceAmount_
        );

        address positionManager = _positionManager;
        IERC20(collateralToken_).approve(positionManager, collateralAmount_);
        IERC20(issuanceToken_).approve(positionManager, issuanceAmount_);

        (poolAddress_, liquidity_, amount0_, amount1_) =
            createPoolAndAddLiquidity(
                token0, token1, amount0, amount1, sqrtPriceX96_
            );

        emit PoolCreated(poolAddress_, amount0_, amount1_, liquidity_);
    }

    // ========================================================================
    // Internal Functions

    // ------------------------------------------------------------------------
    // Validation Functions

    /// @notice Validates that we have sufficient token balances.
    /// @param collateralToken_ The collateral token.
    /// @param issuanceToken_ The issuance token.
    /// @param collateralAmount_ Required collateral amount.
    /// @param issuanceAmount_ Required issuance amount.
    function _validateBalances(
        IERC20 collateralToken_,
        IERC20 issuanceToken_,
        uint collateralAmount_,
        uint issuanceAmount_
    ) internal view {
        if (collateralToken_.balanceOf(address(this)) < collateralAmount_) {
            revert LM_PoolCreator__InsufficientCollateralBalance();
        }
        if (issuanceToken_.balanceOf(address(this)) < issuanceAmount_) {
            revert LM_PoolCreator__InsufficientIssuanceBalance();
        }
    }

    // ------------------------------------------------------------------------
    // Token Ordering Functions

    /// @notice Gets token ordering and amounts for pool creation.
    /// @param collateralToken_ The collateral token address.
    /// @param issuanceToken_ The issuance token address.
    /// @param collateralAmount_ Collateral token amount.
    /// @param issuanceAmount_ Issuance token amount.
    /// @return token0 First token address (lower address).
    /// @return token1 Second token address (higher address).
    /// @return amount0 Amount for token0.
    /// @return amount1 Amount for token1.
    function _getTokenOrderingAndAmounts(
        address collateralToken_,
        address issuanceToken_,
        uint collateralAmount_,
        uint issuanceAmount_
    )
        internal
        pure
        returns (address token0, address token1, uint amount0, uint amount1)
    {
        token0 = collateralToken_ < issuanceToken_
            ? collateralToken_
            : issuanceToken_;
        token1 = collateralToken_ < issuanceToken_
            ? issuanceToken_
            : collateralToken_;

        amount0 =
            token0 == collateralToken_ ? collateralAmount_ : issuanceAmount_;
        amount1 = token1 == issuanceToken_ ? issuanceAmount_ : collateralAmount_;
    }

    // ------------------------------------------------------------------------
    // Pool Creation Helpers

    /// @notice Approves tokens and creates the pool.
    /// @param collateralToken_ The collateral token.
    /// @param issuanceToken_ The issuance token.
    /// @param collateralAmount_ Collateral amount to approve.
    /// @param issuanceAmount_ Issuance amount to approve.
    /// @param token0_ First token address.
    /// @param token1_ Second token address.
    /// @param amount0_ Amount for token0.
    /// @param amount1_ Amount for token1.
    /// @param sqrtPriceX96_ Initial price for the pool.
    function _approveTokensAndCreatePool(
        IERC20 collateralToken_,
        IERC20 issuanceToken_,
        uint collateralAmount_,
        uint issuanceAmount_,
        address token0_,
        address token1_,
        uint amount0_,
        uint amount1_,
        uint160 sqrtPriceX96_
    )
        internal
        returns (
            address poolAddress,
            uint128 liquidity,
            uint amount0Out,
            uint amount1Out
        )
    {
        address positionManager = _positionManager;

        collateralToken_.approve(positionManager, collateralAmount_);
        issuanceToken_.approve(positionManager, issuanceAmount_);

        (poolAddress, liquidity, amount0Out, amount1Out) =
            createPoolAndAddLiquidity(
                token0_, token1_, amount0_, amount1_, sqrtPriceX96_
            );

        emit PoolCreated(poolAddress, amount0Out, amount1Out, liquidity);
    }

    /// @notice Creates a pool and adds liquidity to it.
    /// @dev Must be implemented by child contracts.
    /// @param token0_ The address of the first token.
    /// @param token1_ The address of the second token.
    /// @param amount0Desired_ The desired amount of token0 to add.
    /// @param amount1Desired_ The desired amount of token1 to add.
    /// @param sqrtPriceX96_ The initial sqrt price of the pool.
    /// @return poolAddress The address of the created pool.
    /// @return liquidity The amount of liquidity added.
    /// @return amount0 The actual amount of token0 added.
    /// @return amount1 The actual amount of token1 added.
    function createPoolAndAddLiquidity(
        address token0_,
        address token1_,
        uint amount0Desired_,
        uint amount1Desired_,
        uint160 sqrtPriceX96_
    )
        internal
        virtual
        returns (
            address poolAddress,
            uint128 liquidity,
            uint amount0,
            uint amount1
        );
}
