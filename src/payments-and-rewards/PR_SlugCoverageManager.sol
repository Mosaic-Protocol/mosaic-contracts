// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    PR_IV4LiquidityOperator
} from "@pr/interfaces/PR_IV4LiquidityOperator.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";
import {
    PR_ISlugCurveAmountCalculator
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator.sol";
import {
    PR_ISlugLiquidityParametersCalculator
} from "@pr/interfaces/PR_ISlugLiquidityParametersCalculator.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// External Interfaces
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {IERC721} from "forge-std/interfaces/IERC721.sol";
import {IERC20} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";

// External Dependencies
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";

// External Libraries
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {FullMath} from "v4-core/libraries/FullMath.sol";
import {FixedPoint96} from "v4-core/libraries/FixedPoint96.sol";
import {Actions} from "v4-periphery/src/libraries/Actions.sol";

/**
 * @title   Mosaic Slug Coverage Manager
 *
 * @notice  This contract manages the creation and maintenance of liquidity slugs for the pool.
 *
 * @dev     Handles seeding initial liquidity slugs and proactive coverage maintenance.
 *          Implements {PR_ISlugCoverageManager} interface.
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
contract PR_SlugCoverageManager is
    PR_ISlugCoverageManager,
    CP_Module,
    B_DependencyReceiver
{
    using SafeERC20 for IERC20;
    using PoolIdLibrary for PoolKey;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(CP_Module)
        returns (bool supported_)
    {
        return interfaceId_ == type(PR_ISlugCoverageManager).interfaceId
            || interfaceId_ == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev Array of token IDs for positive range slugs
    uint[] public slugIds;

    /// @dev Indicates whether the slug coverage manager has finished
    /// @dev    Set to true when the pool has graduated
    bool public isToken0;

    /// @notice Cached upper slug boundary for O(1) access
    /// @dev    Stores the highest tickUpper among all active slugs
    int24 public upperSlugBoundary;

    /// @notice Cached lower slug boundary for O(1) access
    /// @dev    Stores the lowest tickLower among all active slugs
    int24 public lowerSlugBoundary;

    /// @notice Starting tick (price at zero sales); used as origin for slug ranges in getRange
    /// @dev    Set in initialSeed; default 0 preserves prior behavior if getRange is called before seed
    int24 public startingTick;

    /// @dev Indicates whether the slug coverage manager has finished
    /// @dev    Set to true when the pool has graduated
    bool public isFinished;

    /// @notice Pool key for the Uniswap V4 pool managed by this coverage manager
    /// @dev Set once via setPoolKeyAndHook after pool initialization
    PoolKey public poolKey;

    /// @notice Position manager for minting/burning slug positions
    /// @dev Received via DependencyReceiver mechanism
    PR_IV4LiquidityOperator public liquidityOperator;

    /// @notice Curve amount calculator for calculating curve token amounts
    /// @dev Received via DependencyReceiver mechanism
    PR_ISlugCurveAmountCalculator public slugCurveAmountCalculator;

    /// @notice Liquidity parameters calculator for calculating liquidity parameters
    /// @dev Received via DependencyReceiver mechanism
    PR_ISlugLiquidityParametersCalculator public
        slugLiquidityParametersCalculator;

    /// @notice Address of the hook contract that holds the tokens
    /// @dev Set once via setPoolKeyAndHook, used for token transfers
    address public hook;

    /// @notice Configuration for dynamic slug positioning, rebalancing behavior and max supply.
    RebalancingConfig private _rebalancingConfig;

    /// @dev Storage gap for future upgrades
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata_,
        bytes memory configData_
    ) external override(CP_IModule, CP_Module) initializer {
        __Module_init(orchestrator_, metadata_);
        _rebalancingConfig = abi.decode(configData_, (RebalancingConfig));
    }

    //--------------------------------------------------------------------------
    // Dependency Receiver Functions

    /// @inheritdoc B_DependencyReceiver
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds_, uint8 writeIndex_)
    {
        (interfaceIds_, writeIndex_) =
            super._getDependencyInterfaceIds(extraSize_ + 3);
        interfaceIds_[writeIndex_] = type(PR_IV4LiquidityOperator).interfaceId;
        writeIndex_++;
        interfaceIds_[writeIndex_] =
        type(PR_ISlugCurveAmountCalculator).interfaceId;
        writeIndex_++;
        interfaceIds_[writeIndex_] =
        type(PR_ISlugLiquidityParametersCalculator).interfaceId;
        writeIndex_++;
    }

    /// @inheritdoc B_DependencyReceiver
    function _supplyDependencies(address[] memory dependencies_)
        internal
        virtual
        override
        returns (uint8 readIndex_)
    {
        readIndex_ = super._supplyDependencies(dependencies_);
        liquidityOperator = PR_IV4LiquidityOperator(dependencies_[readIndex_]);
        readIndex_++;
        slugCurveAmountCalculator =
            PR_ISlugCurveAmountCalculator(dependencies_[readIndex_]);
        readIndex_++;
        slugLiquidityParametersCalculator =
            PR_ISlugLiquidityParametersCalculator(dependencies_[readIndex_]);
        readIndex_++;

        // Approve liquidityOperator to operate on all positions (present and future)
        // This is required for increaseLiquidity operations during afterSwap
        // Since SlugCoverageManager is the owner of positions created via mintPosition,
        // it must approve liquidityOperator to operate on them
        if (address(liquidityOperator) != address(0)) {
            IPositionManager posMgr = liquidityOperator.positionManager();
            IERC721(address(posMgr))
                .setApprovalForAll(address(liquidityOperator), true);
        }
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @notice Ensures that the slug coverage manager has not finished
    /// @dev    Prevents further operations if the pool has graduated
    modifier onlyNotFinished() {
        _onlyNotFinished();
        _;
    }

    /// @dev	Verifies that the caller is an active module.
    /// @param  module The address of the module.
    modifier onlyModule(address module) {
        _onlyModule(module);
        _;
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @notice Set the pool key for this coverage manager
    /// @dev Can only be called once (when poolKey.hooks is zero address)
    ///      Must be called by hook after pool initialization
    /// @notice Set the pool key and hook address for this coverage manager
    /// @dev Can only be called once (when poolKey.hooks is zero address)
    ///      Must be called after pool initialization
    /// @param poolKey_ The Uniswap V4 pool key
    /// @param hook_ Address of the hook contract that holds tokens
    function setPoolKeyAndHook(PoolKey memory poolKey_, address hook_)
        external
        onlyNotFinished
    {
        if (address(poolKey.hooks) != address(0)) {
            revert PR_ISlugCoverageManager.PoolKeyAlreadySet();
        }
        if (hook_ == address(0)) {
            revert PR_ISlugCoverageManager.InvalidHookAddress();
        }
        poolKey = poolKey_;
        hook = hook_;
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Seed initial slugs for the coverage manager
    /// @param ctx_ Context containing token config and calculation parameters
    function initialSeed(InitialSeedContext calldata ctx_)
        external
        override
        onlyNotFinished
        onlyModule(_msgSender())
    {
        // Validate pool is initialized
        if (poolKey.tickSpacing == 0) {
            revert PR_ISlugCoverageManager.PoolNotInitialized();
        }

        // Validate slugs not already seeded
        if (slugIds.length != 0) {
            revert PR_ISlugCoverageManager.SlugsAlreadySeeded();
        }

        isToken0 = ctx_.isToken0;
        startingTick = ctx_.startingTick;

        IPositionManager positionManager = liquidityOperator.positionManager();

        // Transfer all available tokens once before starting the loops
        _transferAllAvailableCurveTokens(ctx_.curveToken);

        liquidityOperator.renewApprovals(poolKey);

        uint24 count = _calculateLimitedSlugCount(
            _rebalancingConfig.slugsAhead,
            ctx_.gamma,
            _rebalancingConfig.slugRangeWidth
        );

        // Get next token ID before minting (PositionManager assigns IDs sequentially)
        uint firstTokenId = positionManager.nextTokenId();

        // Prepare batch actions: for each position we need MINT_POSITION + 2x CLOSE_CURRENCY
        // Total actions = count * 3
        bytes memory actions = new bytes(count * 3);
        bytes[] memory params = new bytes[](count * 3);

        // Build actions and params for each position
        for (uint24 i = 0; i < count; i++) {
            uint actionIndex = uint(i) * 3;

            slugIds.push(firstTokenId + i);

            // Action 0: MINT_POSITION
            actions[actionIndex] = bytes1(uint8(Actions.MINT_POSITION));
            params[actionIndex] = _createMintPositionParams(i, ctx_);

            // Action 1: CLOSE_CURRENCY for currency0
            actions[actionIndex + 1] = bytes1(uint8(Actions.CLOSE_CURRENCY));
            params[actionIndex + 1] = abi.encode(poolKey.currency0);

            // Action 2: CLOSE_CURRENCY for currency1
            actions[actionIndex + 2] = bytes1(uint8(Actions.CLOSE_CURRENCY));
            params[actionIndex + 2] = abi.encode(poolKey.currency1);
        }

        liquidityOperator.executePositionManagerActions(actions, params, false);

        // Calculate boundary: count * slugRangeWidth must fit in int24
        // count is uint24 (from uint8 slugsAhead), slugRangeWidth is uint24
        // Maximum safe value: type(int24).max = 8,388,607 (2^23 - 1)
        uint totalWidth = uint(count) * uint(_rebalancingConfig.slugRangeWidth);
        if (totalWidth > 8_388_607) {
            revert PR_ISlugCoverageManager.InvalidRebalancingConfig();
        }

        if (isToken0) {
            // casting to 'int256' then 'int24' is safe because we verified totalWidth <= 8_388_607 (type(int24).max) above
            // totalWidth is uint, so casting to int256 is safe (int256 can represent values up to 2^255-1)
            // then casting to int24 is safe because totalWidth <= type(int24).max
            // forge-lint: disable-next-line(unsafe-typecast)
            upperSlugBoundary = startingTick + int24(int(totalWidth));
        } else {
            // casting to 'int256' then 'int24' is safe because we verified totalWidth <= 8_388_607 (type(int24).max) above
            // totalWidth is uint, so casting to int256 is safe (int256 can represent values up to 2^255-1)
            // then casting to int24 is safe because totalWidth <= type(int24).max
            // forge-lint: disable-next-line(unsafe-typecast)
            lowerSlugBoundary = startingTick - int24(int(totalWidth));
        }
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Maintain proactive coverage for the pool
    /// @param ctx_ Context containing token config and calculation parameters
    /// @param useWithoutUnlock_ Whether to use without unlock flag
    function maintainProactiveCoverage(
        ProactiveCoverageContext calldata ctx_,
        bool useWithoutUnlock_
    ) external override onlyNotFinished onlyModule(_msgSender()) {
        // Get current tick from pool using poolKey
        int24 currentTick = _getCurrentTick(ctx_.poolKey, ctx_.poolManager);
        if (currentTick == 0) {
            return;
        }

        // Convert calldata to memory and add internal fields
        InternalProactiveCoverageContext memory internalCtx;
        internalCtx.curveToken = ctx_.curveToken;
        internalCtx.currentTick = _alignTickToSpacing(currentTick, ctx_.poolKey);
        internalCtx.slugRangeWidth = _rebalancingConfig.slugRangeWidth;
        internalCtx.startingTick = ctx_.startingTick;
        internalCtx.gamma = ctx_.gamma;

        if (isToken0) {
            int24 requestedBound = internalCtx.currentTick
                + int24(uint24(_rebalancingConfig.slugsAhead))
                * int24(_rebalancingConfig.slugRangeWidth);
            // Cap targetBound by curve range: slugs must not extend beyond startingTick + gamma
            int24 gammaBound =
                internalCtx.startingTick + int24(internalCtx.gamma);
            internalCtx.targetBound =
                requestedBound < gammaBound ? requestedBound : gammaBound;
            _maintainUpperCoverageInternal(internalCtx, useWithoutUnlock_);
        } else {
            int24 requestedBound = internalCtx.currentTick
                - int24(uint24(_rebalancingConfig.slugsAhead))
                * int24(_rebalancingConfig.slugRangeWidth);
            // Cap targetBound by curve range: slugs must not extend beyond startingTick - gamma
            int24 gammaBound =
                internalCtx.startingTick - int24(internalCtx.gamma);
            internalCtx.targetBound =
                requestedBound > gammaBound ? requestedBound : gammaBound;
            _maintainLowerCoverageInternal(internalCtx, useWithoutUnlock_);
        }
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Remove all active slugs behind during graduation
    /// @param currentTick_ The current tick of the pool
    function finishSlugs(int24 currentTick_)
        external
        override
        onlyNotFinished
        onlyModule(_msgSender())
    {
        (uint[] memory tokenIds, uint count) =
            _getMostSlugsBehind(currentTick_, 4);
        bytes memory actions = new bytes(count + 1);
        bytes[] memory params = new bytes[](count + 1);

        // Iterate over active slugs array
        for (uint24 i = 0; i < count; i++) {
            uint tokenId = tokenIds[i];
            actions[i] = bytes1(uint8(Actions.BURN_POSITION));
            params[i] = abi.encode(tokenId, uint(0), uint(0), bytes(""));
        }

        // Take currency0 and currency1
        actions[count] = bytes1(uint8(Actions.TAKE_PAIR));
        params[count] = abi.encode(
            poolKey.currency0, poolKey.currency1, address(liquidityOperator)
        );

        liquidityOperator.executePositionManagerActions(actions, params, false);

        isFinished = true;
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get a liquidity slug by its position
    /// @param index_ The index of the slug
    /// @return tokenId_ The token ID of the slug
    function getSlugTokenId(uint24 index_)
        public
        view
        override
        returns (uint tokenId_)
    {
        return slugIds[index_];
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get the lower and upper tick bounds of a liquidity slug
    /// @param index_ The index of the slug
    /// @return lower_ The lower tick bound of the slug
    /// @return upper_ The upper tick bound of the slug
    function getRange(uint24 index_)
        public
        view
        override
        returns (int24 lower_, int24 upper_)
    {
        if (isToken0) {
            return (
                // casting to 'int24' is safe because index_ is uint24 and slugRangeWidth is uint24,
                // and the multiplication result fits within int24 range for valid slug indices
                // forge-lint: disable-next-line(unsafe-typecast)
                startingTick + int24(index_ * _rebalancingConfig.slugRangeWidth),
                // forge-lint: disable-next-line(unsafe-typecast)
                startingTick + int24((index_ + 1) * _rebalancingConfig.slugRangeWidth)
            );
        } else {
            return (
                // casting to 'int24' is safe because index_ is uint24 and slugRangeWidth is uint24,
                // and the multiplication result fits within int24 range for valid slug indices
                // forge-lint: disable-next-line(unsafe-typecast)
                startingTick - int24((index_ + 1) * _rebalancingConfig.slugRangeWidth),
                // forge-lint: disable-next-line(unsafe-typecast)
                startingTick - int24(index_ * _rebalancingConfig.slugRangeWidth)
            );
        }
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get the number of slugs in the positive or negative range
    /// @return count_ The number of slugs in the positive or negative range
    function getSlugCount() external view override returns (uint24 count_) {
        return uint24(slugIds.length);
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get the token IDs of all slugs in the positive or negative range
    /// @return tokenIds_ The token IDs of all slugs in the positive or negative range
    function getSlugTokenIds()
        external
        view
        override
        returns (uint[] memory tokenIds_)
    {
        return slugIds;
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get the upper slug boundary
    /// @return boundary_ The upper slug boundary
    function getUpperSlugBoundary()
        external
        view
        override
        returns (int24 boundary_)
    {
        return upperSlugBoundary;
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get the lower slug boundary
    /// @return boundary_ The lower slug boundary
    function getLowerSlugBoundary()
        external
        view
        override
        returns (int24 boundary_)
    {
        return lowerSlugBoundary;
    }

    /// @inheritdoc PR_ISlugCoverageManager
    /// @notice Get rebalancing configuration
    /// @return rebalancingConfig_ The rebalancing configuration
    function rebalancingConfig()
        external
        view
        override
        returns (RebalancingConfig memory rebalancingConfig_)
    {
        rebalancingConfig_ = _rebalancingConfig;
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice Internal function to check if slugs are not finished
    /// @dev    Wrapped modifier logic to reduce code size
    function _onlyNotFinished() internal view {
        if (isFinished) revert PR_ISlugCoverageManager.SlugsAlreadyFinished();
    }

    /// @notice Mint position and store slug
    /// @param alignedLower_ The lower tick bound (aligned to tick spacing)
    /// @param alignedUpper_ The upper tick bound (aligned to tick spacing)
    /// @param params_ The slug parameters
    /// @param useWithoutUnlock_ Whether to use without unlock flag
    /// @return tokenId_ The token ID of the minted position
    /// @dev Uses consolidated _mintPositionInternal to reduce gas and stack depth
    function _mintAndStoreSlug(
        int24 alignedLower_,
        int24 alignedUpper_,
        SlugParams memory params_,
        bool useWithoutUnlock_
    ) internal returns (uint tokenId_) {
        uint tokenId = _mintPositionInternal(
            alignedLower_, alignedUpper_, params_, useWithoutUnlock_
        );

        slugIds.push(tokenId);

        return tokenId;
    }

    /// @notice Transfer tokens from hook to liquidityOperator for slug creation
    /// @param curveTokenAmount_ The amount of curve tokens to transfer
    /// @param curveTokenAddr_ The address of the curve token
    /// @return success_ Whether the tokens were transferred successfully
    ///      Returns false if tokens are insufficient, allowing caller to skip slug creation.
    ///      In test mocks (curveTokenAddr == 0), returns true to allow slug creation without tokens.
    function _transferCurveTokensForSlug(
        uint curveTokenAmount_,
        address curveTokenAddr_
    ) internal virtual returns (bool success_) {
        if (curveTokenAddr_ == address(0)) {
            // In test mocks, curveTokenAddr might be zero - allow slug creation without transfer
            return true;
        }
        IERC20 curveToken = IERC20(curveTokenAddr_);

        // Check if tokens are already in liquidityOperator (transferred by caller)
        uint balance = curveToken.balanceOf(address(liquidityOperator));
        if (balance >= curveTokenAmount_) {
            // Tokens already transferred - no need to transfer again
            return true;
        }

        // Check if hook has sufficient balance
        uint hookBalance = curveToken.balanceOf(hook);
        if (hookBalance < curveTokenAmount_) {
            // Insufficient tokens - skip slug creation
            return false;
        }

        // Transfer tokens from hook to liquidityOperator
        curveToken.safeTransferFrom(
            hook, address(liquidityOperator), curveTokenAmount_
        );
        return true;
    }

    /// @notice Transfer all available tokens from hook to liquidityOperator
    /// @dev Transfers all available balance of both curve from hook to liquidityOperator
    ///      Returns the total available balance in liquidityOperator after transfer
    /// @param curveTokenAddr_ Address of the curve token
    /// @return curveTokenAvailable_ Total available curve tokens in liquidityOperator after transfer
    function _transferAllAvailableCurveTokens(address curveTokenAddr_)
        internal
        returns (uint curveTokenAvailable_)
    {
        IERC20 curveToken = IERC20(curveTokenAddr_);

        // Get hook balance and transfer all available tokens
        uint hookBalance = curveToken.balanceOf(hook);
        if (hookBalance > 0) {
            curveToken.safeTransferFrom(
                hook, address(liquidityOperator), hookBalance
            );
        }

        // Get total available balance after transfer
        return curveToken.balanceOf(address(liquidityOperator));
    }

    /// @notice Mint position if pool is initialized, otherwise just emit event
    /// @dev Consolidated function that replaces _mintPositionIfInitialized, _mintPositionAndEmit, _mintWithParams, and _doMint
    ///      Uses SlugParams struct directly to reduce stack depth and eliminate redundant parameter transformations
    /// @param alignedLower_ Lower tick bound (aligned to tick spacing)
    /// @param alignedUpper_ Upper tick bound (aligned to tick spacing)
    /// @param params_ SlugParams struct containing mint parameters
    /// @param useWithoutUnlock_ Whether to use without unlock flag
    /// @return tokenId_ The token ID of the minted position, or 0 if pool not initialized
    /// @dev Consolidated function that replaces _mintPositionIfInitialized, _mintPositionAndEmit, _mintWithParams, and _doMint
    ///      Uses SlugParams struct directly to reduce stack depth and eliminate redundant parameter transformations
    function _mintPositionInternal(
        int24 alignedLower_,
        int24 alignedUpper_,
        SlugParams memory params_,
        bool useWithoutUnlock_
    ) internal returns (uint tokenId_) {
        // Single check for pool initialization
        if (poolKey.tickSpacing == 0) {
            return 0;
        }

        // Direct transformation to mintPosition parameters based on isToken0
        // Tokens should already be transferred to liquidityOperator before calling this
        if (isToken0) {
            tokenId_ = liquidityOperator.mintPosition(
                poolKey,
                alignedLower_,
                alignedUpper_,
                params_.calculatedLiquidity,
                uint128(params_.curveTokenAmount),
                uint128(params_.collateralTokenAmount),
                address(this),
                useWithoutUnlock_
            );
        } else {
            tokenId_ = liquidityOperator.mintPosition(
                poolKey,
                alignedLower_,
                alignedUpper_,
                params_.calculatedLiquidity,
                uint128(params_.collateralTokenAmount),
                uint128(params_.curveTokenAmount),
                address(this),
                useWithoutUnlock_
            );
        }

        // Emit event (matches original behavior - event always emitted)
        emit LiquiditySlugPlaced(
            tokenId_, alignedLower_, alignedUpper_, params_.calculatedLiquidity
        );

        return tokenId_;
    }

    /// @notice Maintain upper coverage (slugs ahead)
    /// @param ctx_ Internal context for proactive coverage maintenance
    /// @param useWithoutUnlock_ Whether to use without unlock flag
    function _maintainUpperCoverageInternal(
        InternalProactiveCoverageContext memory ctx_,
        bool useWithoutUnlock_
    ) internal {
        int24 newUpperLower = int24(upperSlugBoundary);
        while (newUpperLower < ctx_.targetBound) {
            int24 newUpperUpper = newUpperLower + int24(ctx_.slugRangeWidth);
            bool success = _createNewSlug(
                newUpperLower, newUpperUpper, useWithoutUnlock_, ctx_
            );
            if (!success) {
                break;
            }
            // Sequential slug creation means next lower = current upper
            newUpperLower = newUpperUpper;
        }
        upperSlugBoundary = newUpperLower;
    }

    /// @notice Maintain lower coverage (slugs behind)
    /// @param ctx_ Internal context for proactive coverage maintenance
    /// @param useWithoutUnlock_ Whether to use without unlock flag
    function _maintainLowerCoverageInternal(
        InternalProactiveCoverageContext memory ctx_,
        bool useWithoutUnlock_
    ) internal {
        int24 newLowerUpper = int24(lowerSlugBoundary);
        while (newLowerUpper > ctx_.targetBound) {
            int24 newLower = newLowerUpper - int24(ctx_.slugRangeWidth);
            bool success = _createNewSlug(
                newLower, newLowerUpper, useWithoutUnlock_, ctx_
            );
            if (!success) {
                break;
            }
            // Sequential slug creation means next upper = current lower
            newLowerUpper = newLower;
        }
        lowerSlugBoundary = newLowerUpper;
    }

    /// @param alignedLower_ Aligned lower tick bound
    /// @param alignedUpper_ Aligned upper tick bound
    /// @param useWithoutUnlock_ Whether to use without unlock flag
    /// @param ctx_ Internal context for proactive coverage maintenance
    function _createNewSlug(
        int24 alignedLower_,
        int24 alignedUpper_,
        bool useWithoutUnlock_,
        InternalProactiveCoverageContext memory ctx_
    ) internal virtual returns (bool) {
        SlugParams memory params =
            _calculateSlugParams(alignedLower_, alignedUpper_, ctx_);

        if (params.curveTokenAmount == 0 && params.collateralTokenAmount == 0) {
            return false;
        }

        if (!_transferCurveTokensForSlug(
                params.curveTokenAmount, ctx_.curveToken
            )) {
            return false;
        }

        _mintAndStoreSlug(
            alignedLower_, alignedUpper_, params, useWithoutUnlock_
        );

        return true;
    }

    /// @notice Calculate limited slug count based on gamma constraint
    /// @param slugsAhead_ The desired number of slugs ahead
    /// @param gamma_ The gamma value from context
    /// @param slugRangeWidth_ The width of each slug range
    /// @return count_ The limited slug count (must be less than gamma / slugRangeWidth)
    function _calculateLimitedSlugCount(
        uint24 slugsAhead_,
        uint24 gamma_,
        uint24 slugRangeWidth_
    ) internal pure returns (uint24 count_) {
        count_ = slugsAhead_;

        // Limit count to maximum number of slugs based on gamma
        // count must be less than gamma / slugRangeWidth
        uint24 maxSlugs = gamma_ / slugRangeWidth_;
        if (count_ >= maxSlugs) {
            count_ = maxSlugs > 0 ? maxSlugs - 1 : 0;
        }
    }

    /// @param slugIndex_ The index of the slug
    /// @param ctx_ The initial seed context
    /// @return params_ The mint position parameters
    function _createMintPositionParams(
        uint24 slugIndex_,
        InitialSeedContext calldata ctx_
    ) internal view returns (bytes memory params_) {
        (int24 lower, int24 upper) = getRange(slugIndex_);

        uint totalSlugs = ctx_.gamma / _rebalancingConfig.slugRangeWidth;

        uint supply = _rebalancingConfig.maxSupply;

        uint curveTokenAmount =
            slugCurveAmountCalculator.calculateQuadraticAmount(
                supply, slugIndex_, totalSlugs
            );

        // For initial seed, currentTick equals startingTick
        uint liquidity = slugLiquidityParametersCalculator.calculateLiquidity(
            lower, upper, curveTokenAmount, 0, isToken0
        );

        (uint token0Amount, uint token1Amount) =
            isToken0 ? (curveTokenAmount, uint(0)) : (uint(0), curveTokenAmount);

        return abi.encode(
            poolKey,
            lower,
            upper,
            liquidity,
            token0Amount,
            token1Amount,
            address(this),
            bytes("")
        );
    }

    /// @notice Slug params calculation
    /// @param alignedLower_ The lower tick bound (aligned to tick spacing)
    /// @param alignedUpper_ The upper tick bound (aligned to tick spacing)
    /// @param ctx_ The internal context for proactive coverage maintenance
    /// @return params_ The slug parameters
    function _calculateSlugParams(
        int24 alignedLower_,
        int24 alignedUpper_,
        InternalProactiveCoverageContext memory ctx_
    ) internal view returns (SlugParams memory params_) {
        uint slugIndex = _calculateSlugIndex(
            alignedLower_,
            alignedUpper_,
            ctx_.startingTick,
            _rebalancingConfig.slugRangeWidth
        );

        uint totalSlugs = ctx_.gamma / _rebalancingConfig.slugRangeWidth;

        uint supply = _rebalancingConfig.maxSupply;

        params_.curveTokenAmount =
            slugCurveAmountCalculator.calculateQuadraticAmount(
                supply, slugIndex, totalSlugs
            );

        params_.calculatedLiquidity =
            slugLiquidityParametersCalculator.calculateLiquidity(
                alignedLower_,
                alignedUpper_,
                params_.curveTokenAmount,
                0,
                isToken0
            );
    }

    /// @notice Align ticks to tickSpacing
    /// @param tick_ The tick to align
    /// @param poolKeyParam_ The pool key
    /// @return alignedTick_ The aligned tick
    function _alignTickToSpacing(int24 tick_, PoolKey memory poolKeyParam_)
        internal
        pure
        returns (int24 alignedTick_)
    {
        int24 tickSpacing = int24(uint24(poolKeyParam_.tickSpacing));
        // If pool not initialized, return tick unchanged (for testing)
        if (tickSpacing == 0) {
            return tick_;
        }
        if (tick_ < 0) {
            // For negative ticks, round down (towards more negative)
            // Division before multiplication is intentional for floor rounding
            alignedTick_ =
            // forge-lint: disable-next-line(divide-before-multiply)
                ((tick_ - tickSpacing + 1) / tickSpacing) * tickSpacing;
        } else {
            // For positive ticks, round down (towards zero)
            // Division before multiplication is intentional for floor rounding
            alignedTick_ =
            // forge-lint: disable-next-line(divide-before-multiply)
             (tick_ / tickSpacing) * tickSpacing;
        }
    }

    /// @notice Calculate token amounts for given liquidity considering current pool price
    /// @dev Uses the same logic as getAmountsForLiquidity: considers where current price is relative to range
    /// @param tickLower_ Lower tick bound
    /// @param tickUpper_ Upper tick bound
    /// @param liquidity_ Liquidity amount
    /// @param sqrtPriceX96_ Current sqrt price of the pool
    /// @return amount0_ Amount of token0
    /// @return amount1_ Amount of token1
    function _getAmountsForLiquidity(
        int24 tickLower_,
        int24 tickUpper_,
        uint128 liquidity_,
        uint160 sqrtPriceX96_
    ) internal pure returns (uint amount0_, uint amount1_) {
        if (liquidity_ == 0) return (0, 0);

        uint160 sqrtPriceAX96 = TickMath.getSqrtPriceAtTick(tickLower_);
        uint160 sqrtPriceBX96 = TickMath.getSqrtPriceAtTick(tickUpper_);

        if (sqrtPriceAX96 > sqrtPriceBX96) {
            (sqrtPriceAX96, sqrtPriceBX96) = (sqrtPriceBX96, sqrtPriceAX96);
        }

        // If price is below range: only token0
        if (sqrtPriceX96_ <= sqrtPriceAX96) {
            amount0_ = FullMath.mulDiv(
                uint(liquidity_) << FixedPoint96.RESOLUTION,
                sqrtPriceBX96 - sqrtPriceAX96,
                sqrtPriceBX96
            ) / sqrtPriceAX96;
        }
        // If price is inside range: both tokens
        else if (sqrtPriceX96_ < sqrtPriceBX96) {
            amount0_ = FullMath.mulDiv(
                uint(liquidity_) << FixedPoint96.RESOLUTION,
                sqrtPriceBX96 - sqrtPriceX96_,
                sqrtPriceBX96
            ) / sqrtPriceX96_;
            amount1_ = FullMath.mulDiv(
                liquidity_, sqrtPriceX96_ - sqrtPriceAX96, FixedPoint96.Q96
            );
        }
        // If price is above range: only token1
        else {
            amount1_ = FullMath.mulDiv(
                liquidity_, sqrtPriceBX96 - sqrtPriceAX96, FixedPoint96.Q96
            );
        }
    }

    /// @notice Get current tick from pool
    /// @param poolKey_ The pool key to get the current tick from
    /// @param poolManager_ The pool manager to get the current tick from
    /// @return currentTick_ The current tick of the pool, or 0 if pool not initialized
    /// @dev Virtual so tests can override to inject mock values without a real PoolManager
    function _getCurrentTick(PoolKey memory poolKey_, IPoolManager poolManager_)
        internal
        view
        virtual
        returns (int24 currentTick_)
    {
        if (poolKey_.tickSpacing == 0 || hook == address(0)) {
            return 0;
        }
        if (address(poolManager_) == address(0)) {
            return 0;
        }
        PoolId poolId = poolKey_.toId();
        (uint160 sqrtPriceX96,,,) = StateLibrary.getSlot0(poolManager_, poolId);
        if (sqrtPriceX96 > 0) {
            currentTick_ = TickMath.getTickAtSqrtPrice(sqrtPriceX96);
        }
    }

    /// @notice Calculate slug index from tick position
    /// @dev Helper to reduce stack depth in main function
    /// @param lowerTick_ Lower tick of the slug
    /// @param upperTick_ Upper tick of the slug
    /// @param startingTick_ Starting tick from tickGeometryConfig
    /// @param slugRangeWidth_ Slug range width from rebalancingConfig
    /// @return slugIndex_ The calculated slug index
    function _calculateSlugIndex(
        int24 lowerTick_,
        int24 upperTick_,
        int24 startingTick_,
        uint24 slugRangeWidth_
    ) internal pure returns (uint slugIndex_) {
        // Calculate absolute distance from tick to startingTick (in ticks)
        int lowerDiff = int(lowerTick_) - int(startingTick_);
        // casting to 'uint256' is safe because we check the sign before casting and use absolute value
        // forge-lint: disable-next-line(unsafe-typecast)
        uint absLowerDiff = lowerDiff < 0 ? uint(-lowerDiff) : uint(lowerDiff);

        int upperDiff = int(upperTick_) - int(startingTick_);
        // casting to 'uint256' is safe because we check the sign before casting and use absolute value
        // forge-lint: disable-next-line(unsafe-typecast)
        uint absUpperDiff = upperDiff < 0 ? uint(-upperDiff) : uint(upperDiff);

        // Use the distance that is greater (represents the edge furthest from start)
        uint absTickDiff =
            absLowerDiff > absUpperDiff ? absLowerDiff : absUpperDiff;

        // Convert tick distance to slug index
        // Example: if absTickDiff = 120 and slugRangeWidth = 120, then slugIndex = 1 (first slug)
        return absTickDiff / uint(slugRangeWidth_);
    }

    function _getMostSlugsBehind(int24 currentTick_, uint24 maxCount_)
        internal
        view
        returns (uint[] memory tokenIds_, uint count_)
    {
        if (maxCount_ > slugIds.length) {
            maxCount_ = uint24(slugIds.length);
        }

        uint[] memory tokenIds = new uint[](maxCount_);
        count_ = 0;

        // Iterate over active slugs array
        for (uint24 i = 0; i < maxCount_; i++) {
            (int24 lower, int24 upper) = getRange(i);

            // Skip if is on the current tick
            if (lower <= currentTick_ && upper >= currentTick_) {
                continue;
            }

            tokenIds[count_] = slugIds[i];
            count_++;
        }

        return (tokenIds, count_);
    }

    /// @dev	Verifies that the caller is an active module.
    /// @param  module The address of the module.
    function _onlyModule(address module) internal view {
        if (!orchestrator().isModule(module)) {
            revert NotActiveModule(module);
        }
    }
}
