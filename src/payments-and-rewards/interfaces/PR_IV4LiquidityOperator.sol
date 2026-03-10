// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

// External Interfaces
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";

/**
 * @title   Mosaic V4 Liquidity Operator Interface
 *
 * @notice  This interface defines the functions for managing Uniswap V4 liquidity positions (slugs).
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
interface PR_IV4LiquidityOperator is CP_IModule {
    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a position is minted
    /// @param tokenId The ERC721 token ID of the minted position
    /// @param tickLower Lower tick bound
    /// @param tickUpper Upper tick bound
    /// @param liquidity Amount of liquidity added
    event PositionMinted(
        uint indexed tokenId,
        int24 tickLower,
        int24 tickUpper,
        uint128 liquidity
    );

    /// @notice Emitted when multiple positions are minted in batch
    /// @param tickLowerStart Lower tick bound of the first position
    /// @param tickUpperEnd Upper tick bound of the last position
    /// @param count Number of positions minted
    event PositionsMintedBatch(
        int24 tickLowerStart, int24 tickUpperEnd, uint count
    );

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Thrown when PositionManager is not set
    error PositionManagerNotSet();

    /// @notice Thrown when position minting fails
    error PositionMintFailed();

    /// @notice Error thrown when the caller is not an active module
    error NotActiveModule(address module);

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Mint a liquidity position with both tokens via PositionManager
    /// @dev Encodes the MINT_POSITION action with parameters and calls modifyLiquidities.
    ///      Used for bootstrap liquidity in empty pools.
    /// @param poolKey_ The PoolKey for the Uniswap V4 pool
    /// @param tickLower_ Lower tick bound
    /// @param tickUpper_ Upper tick bound
    /// @param liquidity_ Calculated liquidity amount
    /// @param amount0Max_ Maximum amount of token0 (collateral) to deposit
    /// @param amount1Max_ Maximum amount of token1 (curve token) to deposit
    /// @param owner_ Address that will own the position
    /// @param useWithoutUnlock_ If true, attempts to call PosM.modifyLiquiditiesWithoutUnlock first
    /// @return tokenId_ The ERC721 token ID of the minted position
    function mintPosition(
        PoolKey memory poolKey_,
        int24 tickLower_,
        int24 tickUpper_,
        uint128 liquidity_,
        uint128 amount0Max_,
        uint128 amount1Max_,
        address owner_,
        bool useWithoutUnlock_
    ) external returns (uint tokenId_);

    /// @notice Get the PositionManager address
    /// @return positionManager_ The PositionManager contract address
    function positionManager()
        external
        view
        returns (IPositionManager positionManager_);

    /// @notice Execute position manager actions
    /// @dev Executes the actions and parameters using the PositionManager contract
    /// @param actions_ The actions to perform
    /// @param params_ The parameters to provide for the actions
    /// @param useWithoutUnlock_ If true, attempts to call PosM.modifyLiquiditiesWithoutUnlock first
    /// @return success_ True if the operation was successful
    function executePositionManagerActions(
        bytes memory actions_,
        bytes[] memory params_,
        bool useWithoutUnlock_
    ) external returns (bool success_);

    /// @notice Renew Permit2 approvals for both tokens
    /// @dev Used for special cases like graduation range that require two-sided liquidity
    ///      and may need to renew expired approvals
    /// @param poolKey_ The PoolKey for the Uniswap V4 pool
    function renewApprovals(PoolKey memory poolKey_) external;
}
