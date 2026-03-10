// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

// External Interfaces
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

// External Dependencies
import {PoolKey} from "v4-core/types/PoolKey.sol";

/**
 * @title   Mosaic Slug Coverage Manager Interface
 *
 * @notice  This interface defines the functions for managing the slug coverage for the pool.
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
interface PR_ISlugCoverageManager is CP_IModule {
    // ========================================================================
    // Errors

    /// @notice Thrown when attempting to perform operations after slugs have finished
    error SlugsAlreadyFinished();

    /// @notice Thrown when attempting to set pool key that is already set
    error PoolKeyAlreadySet();

    /// @notice Thrown when attempting to set an invalid hook address
    error InvalidHookAddress();

    /// @notice Thrown when pool is not initialized
    error PoolNotInitialized();

    /// @notice Thrown when attempting to seed slugs that are already seeded
    error SlugsAlreadySeeded();

    /// @notice Thrown when rebalancing config would cause overflow in tick calculations
    error InvalidRebalancingConfig();

    /// @notice Error thrown when the caller is not an active module
    error NotActiveModule(address module);

    // ========================================================================
    // Events

    /// @notice Emitted when a liquidity slug is placed
    /// @param tickLower Lower tick bound
    /// @param tickUpper Upper tick bound
    /// @param liquidity Liquidity amount
    event LiquiditySlugPlaced(
        uint tokenId, int24 tickLower, int24 tickUpper, uint128 liquidity
    );

    /// @notice Emitted when a liquidity slug is removed
    /// @param tokenId The ERC721 token ID
    event LiquiditySlugRemoved(uint indexed tokenId);

    /// @notice Emitted when burning a slug position fails (debug event)
    /// @param tokenId The ERC721 token ID
    /// @param reason Error reason
    event SlugBurnFailed(uint indexed tokenId, bytes reason);

    // ========================================================================
    // Structs

    /// @notice Context for proactive coverage maintenance
    struct ProactiveCoverageContext {
        address curveToken;
        PoolKey poolKey;
        IPoolManager poolManager;
        int24 startingTick;
        uint24 gamma;
    }

    /// @notice Context for initial seed operation (optimized, without unnecessary fields)
    struct InitialSeedContext {
        bool isToken0;
        int24 startingTick;
        address curveToken;
        uint24 gamma;
    }

    /// @notice Struct to reduce stack depth in slug creation
    struct SlugParams {
        uint curveTokenAmount;
        uint collateralTokenAmount;
        uint128 calculatedLiquidity;
    }

    /// @notice Internal context for proactive coverage maintenance with extra computed fields
    struct InternalProactiveCoverageContext {
        address curveToken;
        int24 currentTick;
        uint24 slugRangeWidth;
        int24 startingTick;
        uint24 gamma;
        // Extra fields computed internally
        int24 targetBound;
    }

    /// @notice Configuration for dynamic slug positioning and rebalancing behavior.
    /// @dev    Controls how liquidity slugs are spaced, maintained, and repositioned.
    ///         Includes maxSupply for quadratic slug sizing.
    struct RebalancingConfig {
        /// @notice Width of each liquidity slug in ticks (range covered by a single slug).
        /// @dev    All slugs have the same width. Must be a multiple of tickSpacing.
        ///         Example: slugRangeWidth=600 means each slug covers 600 ticks.
        ///         Larger values = fewer slugs but less price granularity.
        uint24 slugRangeWidth;
        /// @notice Number of slugs to maintain with ticks greater than current tick.
        /// @dev    Absolute tick-based coverage: maintains N slugs above currentTick in absolute terms.
        ///         This ensures liquidity is available in the direction of higher ticks, regardless of price direction.
        ///         Higher values = more coverage above current tick but more gas cost for maintenance.
        ///         Note: This is absolute (tick-based), not relative to price direction.
        uint8 slugsAhead;
        /// @notice Maximum number of curve tokens that can be sold during the bonding curve phase.
        /// @dev    Used by the coverage manager to derive slug sizes from the quadratic distribution.
        uint maxSupply;
    }

    // ========================================================================
    // Functions

    /// @notice Set the pool key for this coverage manager
    /// @dev Can only be called once (when poolKey.hooks is zero address)
    ///      Must be called by hook after pool initialization
    /// @param poolKey_ The pool key to set
    /// @notice Set the pool key and hook address for this coverage manager
    /// @param poolKey_ The Uniswap V4 pool key
    /// @param hook_ Address of the hook contract that holds tokens
    function setPoolKeyAndHook(PoolKey memory poolKey_, address hook_) external;

    /// @notice Remove all active slugs behind during graduation
    /// @param currentTick_ The current tick of the pool
    function finishSlugs(int24 currentTick_) external;

    /// @notice Ensure proactive coverage policy by materializing missing slugs ahead/behind relative to currentTick_
    /// @param ctx_ Context containing token config and calculation parameters
    /// @param useWithoutUnlock_ If true, attempts to use modifyLiquiditiesWithoutUnlock
    function maintainProactiveCoverage(
        ProactiveCoverageContext calldata ctx_,
        bool useWithoutUnlock_
    ) external;

    function initialSeed(InitialSeedContext calldata ctx_) external;

    /// @notice Get a liquidity slug by its salt identifier
    /// @param index_ The index of the slug
    /// @return lower_ The lower tick bound
    /// @return upper_ The upper tick bound
    function getRange(uint24 index_)
        external
        view
        returns (int24 lower_, int24 upper_);

    /// @notice Get the token ID for a slug by its salt identifier
    /// @param index_ The index of the slug
    /// @return tokenId_ The token ID of the position
    function getSlugTokenId(uint24 index_) external view returns (uint tokenId_);

    /// @notice Get the count of active slugs
    /// @return count_ Number of active slugs
    function getSlugCount() external view returns (uint24 count_);

    /// @notice Get all active slug token IDs
    /// @return tokenIds_ Array of all active slug token IDs
    function getSlugTokenIds() external view returns (uint[] memory tokenIds_);

    /// @notice Get the upper slug boundary
    /// @return boundary_ The highest tickUpper among all active slugs
    function getUpperSlugBoundary() external view returns (int24 boundary_);

    /// @notice Get the lower slug boundary
    /// @return boundary_ The lowest tickLower among all active slugs
    function getLowerSlugBoundary() external view returns (int24 boundary_);

    /// @notice Get rebalancing configuration
    /// @return rebalancingConfig The rebalancing configuration
    function rebalancingConfig()
        external
        view
        returns (RebalancingConfig memory);
}

