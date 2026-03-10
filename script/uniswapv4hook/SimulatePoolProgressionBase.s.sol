// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";
import {console} from "forge-std/console.sol";
import {console2} from "forge-std/console2.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IV4LiquidityOperator
} from "@pr/interfaces/PR_IV4LiquidityOperator.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {Position} from "@uniswap/v4-core/src/libraries/Position.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {FixedPoint96} from "@uniswap/v4-core/src/libraries/FixedPoint96.sol";
import {
    LiquidityAmounts
} from "@uniswap/v4-core/test/utils/LiquidityAmounts.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IV4Router} from "@uniswap/v4-periphery/src/interfaces/IV4Router.sol";
import {
    IPositionManager
} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {Actions} from "@uniswap/v4-periphery/src/libraries/Actions.sol";
import {
    PositionInfo,
    PositionInfoLibrary
} from "@uniswap/v4-periphery/src/libraries/PositionInfoLibrary.sol";
import {
    IAllowanceTransfer
} from "permit2/src/interfaces/IAllowanceTransfer.sol";
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";
import {console2} from "forge-std/console2.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {PR_SlugCoverageManager} from "@pr/PR_SlugCoverageManager.sol";

interface IUniversalRouter {
    function execute(
        bytes calldata commands,
        bytes[] calldata inputs,
        uint deadline
    ) external payable;
}

library Commands {
    uint constant V4_SWAP = 0x10;
}

abstract contract SimulatePoolProgressionBase is
    MosaicScript,
    MetadataCollection
{
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;

    IAllowanceTransfer private constant PERMIT2 =
        IAllowanceTransfer(address(0x000000000022D473030F116dDEE9F6B43aC78BA3));

    address internal poolManager = helperConfig.getUniswapV4PoolManager();
    address private routerAddress = helperConfig.getUniswapV4UniversalRouter();
    address private positionManagerAddress =
        helperConfig.getUniswapV4PositionManager();
    CP_IWorkflowCoordinator public orchestratorInstance;
    PoolKey internal _poolKey;
    VM_Hook_CLMM internal _clmmHook;
    PoolId internal _poolId;
    uint internal _swapNumber = 1;
    bool internal _stopOnGraduation = false;

    struct ProgressionRow {
        // CSV fields
        int24 tick;
        uint price;
        int purchaseAmount;
        int tokensReceived;
        uint totalTokensSold;
        uint graduationProgress;
        uint curveTokenBalanceInHook; // Balance of curve token in hook
        uint curveTokenBalanceInPool; // Balance of curve token in pool
        uint collateralTokenBalanceInHook; // Balance of collateral token in hook
        uint collateralTokenBalanceInPool; // Balance of collateral token in pool
        uint curveTokenBalanceInLiquidityOperator; // Balance of curve token in LiquidityOperator
        uint collateralTokenBalanceInLiquidityOperator; // Balance of collateral token in LiquidityOperator
        bool hasGraduated; // true if pool has graduated
        uint protocolFeeCollected; // Protocol fee collected in this operation (0 for sales)
        uint treasuryBalance; // Treasury balance after this operation
        uint totalProceeds; // Total proceeds collected (from state)
    }

    struct ChangeRow {
        string eventType;
        uint timestamp;
        string slugId;
        string range;
        uint liquidity;
        uint token1Amount;
        string action;
        string notes;
    }

    struct EventDebugInfo {
        string extensionAttempts;
        string tokenTransferFailures;
        string slugCreationFailures;
        uint bootstrapLiquidity; // Sum of BootstrapCreated and BootstrapIncreased events
        bool graduationTriggered; // true if TokenGraduated event was emitted
        uint remainingReserves; // Remaining reserves from TokenGraduated event
        uint remainingTokens; // Remaining tokens from TokenGraduated event
        uint maintainProactiveAttempts; // From AheadCoverageMaintenance event
        uint maintainProactiveSuccesses; // From AheadCoverageMaintenance event
        bool proactiveCoverageMaintenanceEmitted; // true if ProactiveCoverageMaintenance event was emitted
        string silentExceptions; // JSON-like string with silent exceptions
        string silentExceptionReasons; // Detailed reasons from silent exceptions (bytes decoded)
        // Maintain minimum slug count debug info
        bool maintainMinimumSlugCountCalled; // true if MaintainMinimumSlugCountStarted was emitted
        uint maintainMinimumSlugCountStartCount; // Starting slug count
        uint maintainMinimumSlugCountTargetCount; // Target slug count (200)
        uint maintainMinimumSlugCountStartBalance; // Starting balance in hook
        bool maintainMinimumSlugCountIsToken0; // Whether isToken0
        uint maintainMinimumSlugCountIterations; // Number of iterations executed
        uint maintainMinimumSlugCountFinalCount; // Final slug count
        string maintainMinimumSlugCountStopReason; // Why loop stopped
        string maintainMinimumSlugCountIterationDetails; // Details from iteration events
    }

    function _init() internal {
        _loadDeploymentInfoFromJson();

        // Find the latest deployed UniswapV4 Hook workflow
        address factoryAddr = proxyDeployments["CP_CoordinatorFactory"];
        require(factoryAddr != address(0), "OrchestratorFactory not found");

        CP_CoordinatorFactory factory = CP_CoordinatorFactory(factoryAddr);
        uint orchestratorCount = factory.getOrchestratorIDCounter();
        require(orchestratorCount > 0, "No orchestrators found");

        address workflowAddress = factory.getOrchestratorByID(orchestratorCount);
        orchestratorInstance = CP_WorkflowCoordinator(workflowAddress);

        _clmmHook = VM_Hook_CLMM(
            payable(address(orchestratorInstance.fundingManager()))
        );

        (bool isToken0, address collateralToken, address curveToken) =
            _clmmHook.tokenConfig();
        address token0 = isToken0 ? curveToken : collateralToken;
        address token1 = isToken0 ? collateralToken : curveToken;

        _poolKey = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: 0,
            tickSpacing: 60,
            hooks: _clmmHook.getPoolKey().hooks
        });

        _poolId = _poolKey.toId();
    }

    /// @notice Log initial state (helper to reduce stack depth)
    function _logInitialState() internal {
        ProgressionRow memory initialState = _captureState();
        // If seeding allocation failed, include error in swapError
        // All state data is saved to CSV - no need to log
        _writeProgressionRow(initialState);
        _recordChange();
    }

    /// @notice Execute a purchase targeting `purchaseAmount` curve tokens (exact input).
    /// @dev Strict amountOutMinimum (96%) during most of the curve; relax to 10% only near
    ///      end of curve (remaining < 10% of targetTokenSells) to avoid V4TooLittleReceived
    ///      while still allowing graduation to be reached.
    function _executePurchaseOfCurveAmount(uint purchaseAmount)
        public
        returns (bool shouldStop)
    {
        VM_IHook_CLMM.BondingCurveState memory state = _clmmHook.getState();
        uint targetTokenSells =
            PR_IGraduationRangeManager(_clmmHook.graduationRangeManager())
        .graduationConfig()
        .targetTokenSells;
        uint remaining = targetTokenSells > state.totalTokensSold
            ? targetTokenSells - state.totalTokensSold
            : 0;

        (uint160 sqrtPriceX96,,,) = StateLibrary.getSlot0(
            IPoolManager(_clmmHook.poolManager()), _poolId
        );
        uint pricePerCurveToken = _calculateCurveTokenPrice(sqrtPriceX96);

        if (pricePerCurveToken > type(uint).max / (purchaseAmount / 1e18)) {
            console.log(
                "  [WARNING] Cannot purchase desired amount - arithmetic overflow"
            );
            return true;
        }

        uint amount = pricePerCurveToken * (purchaseAmount / 1e18);
        // Strict 96% most of the time; relax to 10% only near end of curve (last 10% to graduation)
        uint amountOutMinimum = remaining < targetTokenSells / 10
            ? purchaseAmount / 10
            : purchaseAmount / 100 * 96;

        shouldStop = _executePurchaseAndRecord(amount, amountOutMinimum);
    }

    /// @notice Update remaining to graduation (helper to reduce stack depth)
    function _updateRemainingToGraduation(uint graduationSupply)
        internal
        view
        returns (uint remainingToGraduation, bool shouldStop)
    {
        VM_IHook_CLMM.BondingCurveState memory state = _clmmHook.getState();
        uint currentTokensSold = state.totalTokensSold;
        remainingToGraduation = graduationSupply > currentTokensSold
            ? graduationSupply - currentTokensSold
            : 0;

        if (remainingToGraduation == 0) {
            console.log("  [INFO] Reached graduation threshold at purchase");
            shouldStop = true;
        }
    }

    /// @notice Log purchase progress (helper to reduce stack depth)
    function _logPurchaseProgress(
        uint graduationSupply,
        uint currentPurchaseAmount,
        uint maxPurchaseAmount
    ) internal view {
        VM_IHook_CLMM.BondingCurveState memory stateAfter = _clmmHook.getState();
        uint remainingAfter = graduationSupply > stateAfter.totalTokensSold
            ? graduationSupply - stateAfter.totalTokensSold
            : 0;
        console.log("  [INFO] After purchase");
        console.log("    Tokens sold:", stateAfter.totalTokensSold / 1e18);
        console.log("    Remaining:", remainingAfter / 1e18);
        console.log(
            "    Next purchase amount:", currentPurchaseAmount / 1e18, "tokens"
        );
        console.log(
            "    Max successful purchase so far:",
            maxPurchaseAmount / 1e18,
            "tokens"
        );
    }

    function _executePurchaseAndRecord(
        uint purchaseAmount,
        uint amountOutMinimum
    ) internal returns (bool shouldStop) {
        // Capture state before
        ProgressionRow memory before = _captureState();

        // Capture curve token balance before purchase
        uint curveTokenBalanceBefore = _getCurveTokenBalance();

        // Execute purchase and capture error info
        vm.recordLogs();
        (bool success, string memory errorMsg) =
            _executePurchaseWithError(purchaseAmount, amountOutMinimum);

        // Always capture state after (even if swap failed) to analyze the situation
        ProgressionRow memory afterState = _captureState();

        // Calculate purchase amount and tokens received
        if (success) {
            afterState.purchaseAmount = int(int(purchaseAmount));
            // Tokens received = difference in curve token balance of buyer
            // This is more reliable than totalTokensSold, especially after graduation
            afterState.tokensReceived =
                _calculateTokensReceived(curveTokenBalanceBefore);

            // Fee collected = difference in treasury balance
            if (afterState.treasuryBalance > before.treasuryBalance) {
                afterState.protocolFeeCollected =
                    afterState.treasuryBalance - before.treasuryBalance;
            }
        } else {
            // For failed purchases, fees should be 0
            afterState.protocolFeeCollected = 0;
        }

        if (!success) {
            // If it's PriceLimitAlreadyExceeded, we should stop the simulation
            if (
                keccak256(bytes(errorMsg))
                    == keccak256(bytes("PriceLimitAlreadyExceeded"))
            ) {
                // All state data is saved to CSV - just log minimal error info
                console.log(
                    string.concat(
                        "\n  [ERROR] Purchase failed: PriceLimitAlreadyExceeded"
                    )
                );
                console.log(
                    "  [STOP] Price limit reached - stopping simulation"
                );
                console.log("  [NOTE] All state details are saved in CSV");
                shouldStop = true;
            }
            // Still record the state to analyze what happened
        }

        if (_stopOnGraduation && afterState.hasGraduated) {
            console.log("  [INFO] Graduation triggered - stopping simulation");
            console.log("  [NOTE] All state details are saved in CSV");
            shouldStop = true;
        }

        _swapNumber++;
        _recordChange();

        // Write to CSV (even if swap failed, we want to see the state)
        _writeProgressionRow(afterState);
    }

    /// @notice Overload for backward compatibility - uses 0 as amountOutMinimum
    function _executePurchaseAndRecord(uint purchaseAmount)
        internal
        returns (bool shouldStop)
    {
        return _executePurchaseAndRecord(purchaseAmount, 0);
    }

    function _executeSale(uint saleAmount) internal returns (bool shouldStop) {
        // Capture state before
        ProgressionRow memory before = _captureState();

        // Capture balances before sale
        uint curveTokenBalanceBefore = _getCurveTokenBalance();
        uint collateralTokenBalanceBefore = _getCollateralTokenBalance();

        // Execute sale and capture error info
        vm.recordLogs();
        (bool success, string memory errorMsg) =
            _executeSaleWithError(saleAmount);

        // Always capture state after (even if swap failed) to analyze the situation
        ProgressionRow memory afterState = _captureState();

        // Calculate sale values (negative to represent outflow)
        if (success) {
            // For sales: tokensReceived is negative (curve tokens paid by user)
            // Use balance difference for reliability, especially after graduation
            afterState.tokensReceived =
                _calculateTokensReceived(curveTokenBalanceBefore);

            // For sales: purchaseAmount is negative (collateral received by user)
            // Use balance difference to calculate collateral received
            int collateralReceived =
                _calculateCollateralReceived(collateralTokenBalanceBefore);
            // Negate to represent that user received collateral (outflow from pool perspective)
            afterState.purchaseAmount = -collateralReceived;
        } else {
            // For failed sales, set to 0
            afterState.purchaseAmount = 0;
            afterState.tokensReceived = 0;
        }

        if (!success) {
            // If it's PriceLimitAlreadyExceeded, we should stop the simulation
            if (
                keccak256(bytes(errorMsg))
                    == keccak256(bytes("PriceLimitAlreadyExceeded"))
            ) {
                // All state data is saved to CSV - just log minimal error info
                console.log(
                    string.concat(
                        "\n  [ERROR] Sale failed: PriceLimitAlreadyExceeded"
                    )
                );
                console.log(
                    "  [STOP] Price limit reached - stopping simulation"
                );
                console.log("  [NOTE] All state details are saved in CSV");
                shouldStop = true;
            }
            // Still record the state to analyze what happened
        }

        // Detect changes - record if any structural change occurred

        _swapNumber++;
        _recordChange();

        // Write to CSV (even if swap failed, we want to see the state)
        _writeProgressionRow(afterState);
    }

    function _captureState() internal view returns (ProgressionRow memory) {
        // Get slot0 and state
        (uint160 sqrtPriceX96, int24 tick,,) = StateLibrary.getSlot0(
            IPoolManager(_clmmHook.poolManager()), _poolId
        );
        VM_IHook_CLMM.BondingCurveState memory state = _clmmHook.getState();

        // Build row in parts to reduce stack
        return _buildProgressionRowFromComponents(sqrtPriceX96, tick, state);
    }

    /// @notice Get protocol fee data (helper to reduce stack depth)
    function _getProtocolFeeData(VM_IHook_CLMM.BondingCurveState memory state)
        internal
        view
        returns (
            uint totalProceeds,
            uint treasuryBalance,
            uint protocolFeeCollected,
            uint expectedFee
        )
    {
        totalProceeds = state.totalProceeds;

        // Get fee config
        (uint24 protocolFeeBps, address treasury) = _clmmHook.feeConfig();

        // Get treasury balance
        if (treasury != address(0)) {
            (, address collateralToken,) = _clmmHook.tokenConfig();
            IERC20 collateral = IERC20(collateralToken);
            treasuryBalance = collateral.balanceOf(treasury);
        }

        // Protocol fee collected is calculated per operation, not stored in state
        // We'll calculate it in _executePurchaseAndRecord and _executeSaleAndRecord
        protocolFeeCollected = 0;
        expectedFee = 0;

        return
            (totalProceeds, treasuryBalance, protocolFeeCollected, expectedFee);
    }

    /// @notice Build ProgressionRow from components (helper to reduce stack depth)
    function _buildProgressionRowFromComponents(
        uint160 sqrtPriceX96,
        int24 tick,
        VM_IHook_CLMM.BondingCurveState memory state
    ) internal view returns (ProgressionRow memory) {
        // Calculate price: curve token price in terms of collateral
        uint price = _calculateCurveTokenPrice(sqrtPriceX96);

        // Get coverage data
        PR_ISlugCoverageManager coverageManager =
            PR_ISlugCoverageManager(address(_clmmHook.slugCoverageManager()));
        CaptureStateData memory data =
            _getCaptureStateData(coverageManager, state);

        // Build row
        ProgressionRow memory row =
            _buildProgressionRow(tick, price, state, data);

        // Get graduation status
        row.hasGraduated = _clmmHook.hasGraduated();

        // Get protocol fee data
        (row.totalProceeds, row.treasuryBalance, row.protocolFeeCollected,) =
            _getProtocolFeeData(state);

        return row;
    }

    /// @notice Build ProgressionRow from components (helper to reduce stack depth)
    function _buildProgressionRow(
        int24 tick,
        uint price,
        VM_IHook_CLMM.BondingCurveState memory state,
        CaptureStateData memory data
    ) internal view returns (ProgressionRow memory row) {
        return ProgressionRow({
            tick: tick,
            price: price,
            purchaseAmount: int(0),
            tokensReceived: int(0),
            totalTokensSold: state.totalTokensSold,
            graduationProgress: data.graduationProgress,
            curveTokenBalanceInHook: data.curveTokenBalanceInHook,
            curveTokenBalanceInPool: data.curveTokenBalanceInPool,
            collateralTokenBalanceInHook: data.collateralTokenBalanceInHook,
            collateralTokenBalanceInPool: data.collateralTokenBalanceInPool,
            curveTokenBalanceInLiquidityOperator: data.curveTokenBalanceInLiquidityOperator,
            collateralTokenBalanceInLiquidityOperator: data.collateralTokenBalanceInLiquidityOperator,
            hasGraduated: false,
            protocolFeeCollected: 0,
            treasuryBalance: 0,
            totalProceeds: 0
        });
    }

    struct SlugProcessContext {
        int24 currentTick;
        int24 lowerBound;
        int24 upperBound;
        int24 widthInt;
        bool isToken0;
    }

    struct SlugLoopConfig {
        int24 startingTick;
        int24 stepSize;
        int24 widthInt;
    }

    struct CaptureStateData {
        int24 lowerBound;
        int24 upperBound;
        uint graduationProgress;
        uint curveTokenBalanceInHook;
        uint curveTokenBalanceInPool;
        uint collateralTokenBalanceInHook;
        uint collateralTokenBalanceInPool;
        uint curveTokenBalanceInLiquidityOperator;
        uint collateralTokenBalanceInLiquidityOperator;
    }

    function _getAllSlugConfig(
        PR_ISlugCoverageManager coverageManager,
        int24 currentTick
    )
        internal
        view
        returns (
            int24 lowerBound,
            int24 upperBound,
            int24 startingTick,
            int24 stepSize,
            int24 widthInt
        )
    {
        lowerBound = _getLowerBoundary(coverageManager, currentTick);
        upperBound = _getUpperBoundary(coverageManager, currentTick);

        (startingTick,) = _clmmHook.tickGeometryConfig();
        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            _clmmHook.slugCoverageManager().rebalancingConfig();
        uint24 slugRangeWidth = rebalCfg.slugRangeWidth;
        uint24 tickSpacing = uint24(_poolKey.tickSpacing);

        widthInt = int24(uint24(slugRangeWidth));
        stepSize = int24(uint24(tickSpacing));
        if (stepSize == 0) stepSize = widthInt;
    }

    function _getLowerBoundary(
        PR_ISlugCoverageManager coverageManager,
        int24 currentTick
    ) internal view returns (int24) {
        try coverageManager.getLowerSlugBoundary() returns (int24 lb) {
            return lb;
        } catch {
            // Underflow protection: check if subtraction would underflow
            unchecked {
                if (currentTick < type(int24).min + 120) {
                    return type(int24).min;
                }
                return currentTick - 120;
            }
        }
    }

    function _getUpperBoundary(
        PR_ISlugCoverageManager coverageManager,
        int24 currentTick
    ) internal view returns (int24) {
        try coverageManager.getUpperSlugBoundary() returns (int24 ub) {
            return ub;
        } catch {
            // Overflow protection: check if addition would overflow
            unchecked {
                if (currentTick > type(int24).max - 120) {
                    return type(int24).max;
                }
                return currentTick + 120;
            }
        }
    }

    function _getAlignedTicks(int24 lower, int24 upper)
        internal
        view
        returns (int24 alignedLower, int24 alignedUpper)
    {
        alignedLower = _alignTickToSpacing(lower);
        alignedUpper = _alignTickToSpacing(upper);
    }

    function _recordChange() internal {
        string memory filename = string.concat(
            "simulation/actual/changes/change_",
            _padNumber(_swapNumber, 3),
            ".csv"
        );

        // Get current tick for debug info
        (, int24 currentTick,,) = StateLibrary.getSlot0(
            IPoolManager(_clmmHook.poolManager()), _poolId
        );
        (bool isToken0,,) = _clmmHook.tokenConfig();

        _writeChangeHeader(filename, currentTick, isToken0);
        _writeAllSlugs(filename, currentTick, isToken0);
    }

    struct SlugWriteContext {
        string filename;
        int24 currentTick;
        bool isToken0;
    }

    struct SlugRowData {
        uint tokenId;
        int24 alignedLower;
        int24 alignedUpper;
        uint128 liquidity;
        uint token0Amount;
        uint token1Amount;
        bool containsCurrentTick;
    }

    struct LiquiditySlug {
        int24 tickLower;
        int24 tickUpper;
        uint128 liquidity;
        uint token0Amount;
        uint token1Amount;
        uint tokenId;
    }

    function _writeAllSlugs(
        string memory filename,
        int24 currentTick,
        bool isToken0
    ) internal {
        PR_ISlugCoverageManager coverageManager =
            PR_ISlugCoverageManager(address(_clmmHook.slugCoverageManager()));

        SlugWriteContext memory ctx = SlugWriteContext({
            filename: filename, currentTick: currentTick, isToken0: isToken0
        });

        // Get all active slugs directly from the activeSlugs array
        // This includes bootstrap and all other slugs
        uint24 slugCount = coverageManager.getSlugCount();

        // Logs removed - slug info available in CSV change files
        // console2.log("=== Writing slugs to change file ===");
        // console2.log("Total active slugs:");
        // console2.logUint(activeSlugSalts.length);

        // Iterate over all active slugs
        for (uint24 i = 0; i < slugCount; i++) {
            LiquiditySlug memory slug = _getLiquiditySlug(i);

            // Write this slug to the file
            _writeSlugFromSalt(ctx, slug);
        }

        // Also check for graduation range (not in slugs mapping)
        _writeGraduationRangeIfExists(ctx);
    }

    function _writeSlugFromSalt(
        SlugWriteContext memory ctx,
        LiquiditySlug memory slug
    ) internal {
        SlugRowData memory rowData = _prepareSlugRowData(ctx, slug);
        _writeSlugRow(ctx.filename, rowData, ctx.currentTick, ctx.isToken0);
    }

    function _prepareSlugRowData(
        SlugWriteContext memory ctx,
        LiquiditySlug memory slug
    ) internal view returns (SlugRowData memory) {
        // Check if contains current tick
        bool containsCurrentTick = slug.tickLower <= ctx.currentTick
            && slug.tickUpper >= ctx.currentTick;
        return SlugRowData({
            tokenId: slug.tokenId,
            alignedLower: slug.tickLower,
            alignedUpper: slug.tickUpper,
            liquidity: slug.liquidity,
            token0Amount: slug.token0Amount,
            token1Amount: slug.token1Amount,
            containsCurrentTick: containsCurrentTick
        });
    }

    function _writeSlugRow(
        string memory filename,
        SlugRowData memory rowData,
        int24 currentTick,
        bool isToken0
    ) internal {
        string memory existingContent = vm.readFile(filename);
        string memory newLine =
            _buildSlugRowLine(rowData, currentTick, isToken0);
        vm.writeFile(filename, string.concat(existingContent, newLine));
    }

    function _buildSlugRowLine(
        SlugRowData memory rowData,
        int24 currentTick,
        bool isToken0
    ) internal view returns (string memory) {
        return string.concat(
            vm.toString(rowData.tokenId),
            ",",
            vm.toString(rowData.alignedLower),
            ",",
            vm.toString(rowData.alignedUpper),
            ",",
            vm.toString(rowData.liquidity),
            ",",
            vm.toString(rowData.token0Amount),
            ",",
            vm.toString(rowData.token1Amount),
            ",Active,",
            rowData.containsCurrentTick ? "YES" : "NO",
            "\n"
        );
    }

    /// @notice Write graduation range if it exists (not in slugs mapping)
    /// @dev Gets the saved range ticks from GraduationRangeManager and checks if position exists
    function _writeGraduationRangeIfExists(SlugWriteContext memory ctx)
        internal
    {
        // Get graduationRangeManager from hook
        PR_IGraduationRangeManager graduationRangeManager =
            _clmmHook.graduationRangeManager();

        // Check if graduation range manager exists and has a range created
        if (address(graduationRangeManager) == address(0)) {
            return;
        }

        // Get saved range ticks from storage
        int24 alignedLower = graduationRangeManager.graduationRangeLower();
        int24 alignedUpper = graduationRangeManager.graduationRangeUpper();
        uint tokenId = graduationRangeManager.graduationRangeTokenId();

        LiquiditySlug memory liquiditySlug = _getLiquiditySlugFromTokenIdAndRange(
            tokenId, alignedLower, alignedUpper
        );

        // Build row data for graduation range
        SlugRowData memory rowData = _prepareSlugRowData(ctx, liquiditySlug);

        // Write graduation range with special ID
        _writeGraduationRangeRow(
            ctx.filename, rowData, ctx.currentTick, ctx.isToken0
        );
    }

    /// @notice Print graduation range information (tokenId, ticks, liquidity, token amounts)
    function _printGraduationRangeInfo() internal view {
        // Get graduationRangeManager from hook
        PR_IGraduationRangeManager graduationRangeManager =
            _clmmHook.graduationRangeManager();

        // Get saved range ticks from storage
        int24 alignedLower = graduationRangeManager.graduationRangeLower();
        int24 alignedUpper = graduationRangeManager.graduationRangeUpper();
        uint tokenId = graduationRangeManager.graduationRangeTokenId();

        console.log("Graduation at Swap Number:", _swapNumber);
        console.log("Graduation range tokenId:", tokenId);
        console.log("Graduation range lower:", alignedLower);
        console.log("Graduation range upper:", alignedUpper);

        LiquiditySlug memory liquiditySlug = _getLiquiditySlugFromTokenIdAndRange(
            tokenId, alignedLower, alignedUpper
        );

        console.log("Position liquidity:", liquiditySlug.liquidity);

        // Calculate token amounts
        console.log("Token0 amount:", liquiditySlug.token0Amount);
        console.log("Token1 amount:", liquiditySlug.token1Amount);
    }

    /// @notice Write graduation range row to change file
    function _writeGraduationRangeRow(
        string memory filename,
        SlugRowData memory rowData,
        int24 currentTick,
        bool isToken0
    ) internal {
        string memory existingContent = vm.readFile(filename);
        string memory newLine =
            _buildGraduationRangeRowLine(rowData, currentTick, isToken0);
        vm.writeFile(filename, string.concat(existingContent, newLine));
    }

    /// @notice Build graduation range row line
    function _buildGraduationRangeRowLine(
        SlugRowData memory rowData,
        int24 currentTick,
        bool isToken0
    ) internal view returns (string memory) {
        // Generate special ID for graduation range
        string memory slugId =
            string.concat("graduation_range_", vm.toString(rowData.tokenId));

        return string.concat(
            slugId,
            ",",
            vm.toString(rowData.alignedLower),
            ",",
            vm.toString(rowData.alignedUpper),
            ",",
            vm.toString(rowData.liquidity),
            ",",
            vm.toString(rowData.token0Amount),
            ",",
            vm.toString(rowData.token1Amount),
            ",Active,",
            rowData.containsCurrentTick ? "YES" : "NO",
            "\n"
        );
    }

    function _alignTickToSpacing(int24 tick_) internal view returns (int24) {
        int24 tickSpacing = _poolKey.tickSpacing;
        if (tickSpacing == 0) return tick_;

        unchecked {
            if (tick_ < 0) {
                // Check for underflow when subtracting tickSpacing
                if (tick_ < type(int24).min + tickSpacing) {
                    // If underflow would occur, return minimum aligned tick
                    return (type(int24).min / tickSpacing) * tickSpacing;
                }
                return ((tick_ - tickSpacing + 1) / tickSpacing) * tickSpacing;
            } else {
                return (tick_ / tickSpacing) * tickSpacing;
            }
        }
    }

    /// @notice Get curve token balance of deployer
    function _getCurveTokenBalance() internal view returns (uint) {
        (,, address curveTokenAddr) = _clmmHook.tokenConfig();
        IERC20 curveToken = IERC20(curveTokenAddr);
        return curveToken.balanceOf(deployer);
    }

    /// @notice Calculate tokens received based on balance difference
    /// @param curveTokenBalanceBefore Balance before purchase
    /// @return tokensReceived Difference in balance (positive for purchase, negative for sale)
    function _calculateTokensReceived(uint curveTokenBalanceBefore)
        internal
        view
        returns (int)
    {
        uint curveTokenBalanceAfter = _getCurveTokenBalance();
        if (curveTokenBalanceAfter > curveTokenBalanceBefore) {
            // Purchase: balance increased
            return int(int(curveTokenBalanceAfter - curveTokenBalanceBefore));
        } else if (curveTokenBalanceAfter < curveTokenBalanceBefore) {
            // Sale: balance decreased (return negative)
            return -int(int(curveTokenBalanceBefore - curveTokenBalanceAfter));
        }
        return 0;
    }

    /// @notice Get collateral token balance of deployer
    function _getCollateralTokenBalance() internal view returns (uint) {
        (, address collateralTokenAddr,) = _clmmHook.tokenConfig();
        IERC20 collateralToken = IERC20(collateralTokenAddr);
        return collateralToken.balanceOf(deployer);
    }

    /// @notice Calculate collateral received based on balance difference
    /// @param collateralTokenBalanceBefore Balance before sale
    /// @return collateralReceived Difference in balance (positive value, will be negated for sale)
    function _calculateCollateralReceived(uint collateralTokenBalanceBefore)
        internal
        view
        returns (int)
    {
        uint collateralTokenBalanceAfter = _getCollateralTokenBalance();
        if (collateralTokenBalanceAfter > collateralTokenBalanceBefore) {
            // Sale: collateral balance increased (return positive, will be negated)
            return int(
                int(collateralTokenBalanceAfter - collateralTokenBalanceBefore)
            );
        }
        return 0;
    }

    function _executePurchase(uint amount) internal returns (bool) {
        (bool success,) = _executePurchaseWithError(amount);
        return success;
    }

    function _executePurchaseWithError(uint amount, uint amountOutMinimum)
        internal
        returns (bool success, string memory errorMsg)
    {
        (bool isToken0, address collateralToken,) = _clmmHook.tokenConfig();

        IERC20 collateral = IERC20(collateralToken);

        // Mint if needed
        uint balance = collateral.balanceOf(deployer);
        if (balance < amount) {
            vm.startBroadcast();
            ERC20Mock(address(collateral)).mint(deployer, amount - balance);
            vm.stopBroadcast();
        }

        // Prepare Permit2
        _preparePermit2(collateral, amount);

        // Execute swap
        return _executeSwapWithError(
            collateral, amount, true, isToken0, amountOutMinimum
        );
    }

    /// @notice Overload for backward compatibility - uses 0 as amountOutMinimum
    function _executePurchaseWithError(uint amount)
        internal
        returns (bool success, string memory errorMsg)
    {
        return _executePurchaseWithError(amount, 0);
    }

    function _executeSaleWithError(uint amount)
        internal
        returns (bool success, string memory errorMsg)
    {
        (bool isToken0, address collateralToken, address curveToken) =
            _clmmHook.tokenConfig();

        IERC20 curve = IERC20(curveToken);

        // Mint if needed
        uint balance = curve.balanceOf(deployer);
        if (balance < amount) {
            vm.startBroadcast();
            ERC20Mock(address(curve)).mint(deployer, amount - balance);
            vm.stopBroadcast();
        }

        // Prepare Permit2
        _preparePermit2(curve, amount);

        // Execute swap (opposite direction) - no amountOutMinimum for sales
        return _executeSwapWithError(curve, amount, false, isToken0, 0);
    }

    function _executeSwap(
        IERC20 inputToken,
        uint amount,
        bool isPurchase,
        bool isToken0
    ) internal returns (bool) {
        (bool success,) = _executeSwapWithError(
            inputToken, amount, isPurchase, isToken0, 0
        );
        return success;
    }

    function _executeSwapWithError(
        IERC20 inputToken,
        uint amount,
        bool isPurchase,
        bool isToken0,
        uint amountOutMinimum
    ) internal returns (bool success, string memory errorMsg) {
        (bytes memory commands, bytes[] memory inputs) =
            _prepareSwapParams(amount, isPurchase, isToken0, amountOutMinimum);

        IUniversalRouter router = IUniversalRouter(payable(routerAddress));

        vm.startBroadcast();

        // try
        router.execute(commands, inputs, block.timestamp + 300);
        // {
        vm.stopBroadcast();
        return (true, "None");
        // } catch Error(string memory reason) {
        //     vm.stopBroadcast();
        //     uint afterx = block.timestamp;
        //     console.log("Swap time:", afterx - beforex);
        //     return (false, reason, estimatedGas);
        // } catch (bytes memory lowLevelData) {
        //     vm.stopBroadcast();
        //     uint afterx = block.timestamp;
        //     console.log("Swap time:", afterx - beforex);
        //     return _handleSwapError(lowLevelData, estimatedGas);
        // }
    }

    function _handleSwapError(bytes memory lowLevelData, uint estimatedGas)
        internal
        view
        returns (bool success, string memory errorMsg, uint)
    {
        // Check if it's PriceLimitAlreadyExceeded error (selector: 0x7c9c6e8f)
        if (lowLevelData.length >= 4) {
            bytes4 errorSelector = bytes4(lowLevelData);
            if (errorSelector == bytes4(0x7c9c6e8f)) {
                return (false, "PriceLimitAlreadyExceeded", estimatedGas);
            }
            // Check if it's WrappedError (selector: 0x90bfb865)
            if (errorSelector == bytes4(0x90bfb865)) {
                (bool decodedSuccess, string memory decodedError) =
                    _decodeWrappedError(lowLevelData);
                return (decodedSuccess, decodedError, estimatedGas);
            }
            // Try to decode Error(string) - selector 0x08c379a0
            if (errorSelector == bytes4(0x08c379a0) && lowLevelData.length > 4)
            {
                // Skip selector (4 bytes) and decode the string
                bytes memory reasonBytes = new bytes(lowLevelData.length - 4);
                for (uint i = 4; i < lowLevelData.length; i++) {
                    reasonBytes[i - 4] = lowLevelData[i];
                }
                (string memory reason) = abi.decode(reasonBytes, (string));
                return (false, reason, estimatedGas);
            }
            // Return error selector for debugging
            string memory errorHex =
                string.concat("0x", _bytes4ToHex(errorSelector));
            return (false, string.concat("Error:", errorHex), estimatedGas);
        }

        return (false, "UnknownError", estimatedGas);
    }

    function _prepareSwapParams(
        uint amount,
        bool isPurchase,
        bool isToken0,
        uint amountOutMinimum
    ) internal view returns (bytes memory commands, bytes[] memory inputs) {
        commands = abi.encodePacked(uint8(Commands.V4_SWAP));
        inputs = new bytes[](1);

        bytes memory actions = abi.encodePacked(
            uint8(Actions.SWAP_EXACT_IN_SINGLE),
            uint8(Actions.SETTLE_ALL),
            uint8(Actions.TAKE_ALL)
        );
        bytes[] memory params = new bytes[](3);

        Currency inputCurrency;
        Currency outputCurrency;
        bool zeroForOne;

        if (isPurchase) {
            // Purchase: collateral -> curve
            if (isToken0) {
                inputCurrency = _poolKey.currency1; // collateral
                outputCurrency = _poolKey.currency0; // curve
                zeroForOne = false;
            } else {
                inputCurrency = _poolKey.currency0; // collateral
                outputCurrency = _poolKey.currency1; // curve
                zeroForOne = true;
            }
        } else {
            // Sale: curve -> collateral
            if (isToken0) {
                inputCurrency = _poolKey.currency0; // curve
                outputCurrency = _poolKey.currency1; // collateral
                zeroForOne = true;
            } else {
                inputCurrency = _poolKey.currency1; // curve
                outputCurrency = _poolKey.currency0; // collateral
                zeroForOne = false;
            }
        }

        params[0] = abi.encode(
            IV4Router.ExactInputSingleParams({
                poolKey: _poolKey,
                zeroForOne: zeroForOne,
                amountIn: uint128(amount),
                amountOutMinimum: uint128(amountOutMinimum),
                hookData: bytes("")
            })
        );
        params[1] = abi.encode(inputCurrency, type(uint).max);
        params[2] = abi.encode(outputCurrency, uint(0));
        inputs[0] = abi.encode(actions, params);
    }

    function _preparePermit2(IERC20 token, uint amount) internal {
        vm.startBroadcast();
        token.approve(address(PERMIT2), type(uint).max);
        PERMIT2.approve(
            address(token), routerAddress, uint160(amount), type(uint48).max
        );
        vm.stopBroadcast();
    }

    function _getCoverageBounds(PR_ISlugCoverageManager coverageManager)
        internal
        view
        returns (int24 lower, int24 upper)
    {
        lower = coverageManager.getLowerSlugBoundary();
        upper = coverageManager.getUpperSlugBoundary();
    }

    struct TokenBalances {
        uint curveTokenBalanceInHook;
        uint curveTokenBalanceInPool;
        uint collateralTokenBalanceInHook;
        uint collateralTokenBalanceInPool;
        uint curveTokenBalanceInLiquidityOperator;
        uint collateralTokenBalanceInLiquidityOperator;
    }

    /// @notice Get pool liquidity and graduation progress (helper to reduce stack depth)
    function _getGraduationProgress(
        VM_IHook_CLMM.BondingCurveState memory state
    ) internal view returns (uint) {
        uint targetTokenSells =
            PR_IGraduationRangeManager(_clmmHook.graduationRangeManager())
        .graduationConfig()
        .targetTokenSells;
        uint graduationProgress = _calculateGraduationProgress(
            state.totalTokensSold, targetTokenSells
        );

        return graduationProgress;
    }

    /// @notice Get token balances in hook, pool, and LiquidityOperator (helper to reduce stack depth)
    function _getTokenBalances(PR_ISlugCoverageManager coverageManager)
        internal
        view
        returns (TokenBalances memory)
    {
        (
            uint curveTokenBalanceInHook,
            uint curveTokenBalanceInPool,
            uint collateralTokenBalanceInHook,
            uint collateralTokenBalanceInPool
        ) = _getHookBalances(coverageManager);

        // Get balances from LiquidityOperator
        (
            uint curveTokenBalanceInLiquidityOperator,
            uint collateralTokenBalanceInLiquidityOperator
        ) = _getLiquidityOperatorBalances();

        return TokenBalances({
            curveTokenBalanceInHook: curveTokenBalanceInHook,
            curveTokenBalanceInPool: curveTokenBalanceInPool,
            collateralTokenBalanceInHook: collateralTokenBalanceInHook,
            collateralTokenBalanceInPool: collateralTokenBalanceInPool,
            curveTokenBalanceInLiquidityOperator: curveTokenBalanceInLiquidityOperator,
            collateralTokenBalanceInLiquidityOperator: collateralTokenBalanceInLiquidityOperator
        });
    }

    /// @notice Build CaptureStateData from components (helper to reduce stack depth)
    function _buildCaptureStateData(
        int24 lowerBound,
        int24 upperBound,
        uint graduationProgress,
        TokenBalances memory balances
    ) internal view returns (CaptureStateData memory) {
        return CaptureStateData({
            lowerBound: lowerBound,
            upperBound: upperBound,
            graduationProgress: graduationProgress,
            curveTokenBalanceInHook: balances.curveTokenBalanceInHook,
            curveTokenBalanceInPool: balances.curveTokenBalanceInPool,
            collateralTokenBalanceInHook: balances.collateralTokenBalanceInHook,
            collateralTokenBalanceInPool: balances.collateralTokenBalanceInPool,
            curveTokenBalanceInLiquidityOperator: balances.curveTokenBalanceInLiquidityOperator,
            collateralTokenBalanceInLiquidityOperator: balances.collateralTokenBalanceInLiquidityOperator
        });
    }

    function _getCaptureStateData(
        PR_ISlugCoverageManager coverageManager,
        VM_IHook_CLMM.BondingCurveState memory state
    ) internal view returns (CaptureStateData memory) {
        (int24 lowerBound, int24 upperBound) =
            _getCoverageBounds(coverageManager);
        uint graduationProgress = _getGraduationProgress(state);
        TokenBalances memory balances = _getTokenBalances(coverageManager);

        return _buildCaptureStateData(
            lowerBound, upperBound, graduationProgress, balances
        );
    }

    /// @notice Calculate graduation progress (helper to reduce stack depth)
    function _calculateGraduationProgress(
        uint totalTokensSold,
        uint graduationSupply
    ) internal view returns (uint) {
        return graduationSupply > 0
            ? (totalTokensSold * 10_000) / graduationSupply
            : 0;
    }

    /// @notice Sum token amounts from all active slugs (helper to reduce stack depth)
    /// @dev Calculates current token amounts based on actual position liquidity, not initial values
    /// @return totalToken0Amount Sum of current token0Amount from all active slugs
    /// @return totalToken1Amount Sum of current token1Amount from all active slugs
    function _sumTokensInSlugs(PR_ISlugCoverageManager coverageManager)
        internal
        view
        returns (uint totalToken0Amount, uint totalToken1Amount)
    {
        uint24 slugCount = coverageManager.getSlugCount();

        for (uint24 i = 0; i < slugCount; i++) {
            LiquiditySlug memory slug = _getLiquiditySlug(i);

            totalToken0Amount += slug.token0Amount;
            totalToken1Amount += slug.token1Amount;
        }
    }

    /// @notice Get balances for both tokens in LiquidityOperator (helper to reduce stack depth)
    /// @return curveTokenBalanceInLiquidityOperator Balance of curve token in LiquidityOperator
    /// @return collateralTokenBalanceInLiquidityOperator Balance of collateral token in LiquidityOperator
    function _getLiquidityOperatorBalances()
        internal
        view
        returns (
            uint curveTokenBalanceInLiquidityOperator,
            uint collateralTokenBalanceInLiquidityOperator
        )
    {
        try PR_SlugCoverageManager(address(_clmmHook.slugCoverageManager()))
            .liquidityOperator() returns (
            PR_IV4LiquidityOperator liquidityOperator
        ) {
            if (address(liquidityOperator) == address(0)) {
                return (0, 0);
            }

            try _clmmHook.tokenConfig() returns (
                bool isToken0,
                address collateralTokenAddr,
                address curveTokenAddr
            ) {
                // Get balances in LiquidityOperator
                curveTokenBalanceInLiquidityOperator = IERC20(curveTokenAddr)
                    .balanceOf(address(liquidityOperator));
                collateralTokenBalanceInLiquidityOperator = IERC20(
                        collateralTokenAddr
                    ).balanceOf(address(liquidityOperator));
            } catch {
                // If tokenConfig fails, return zeros
                return (0, 0);
            }
        } catch {
            // If liquidityOperator() fails, return zeros
            return (0, 0);
        }
    }

    /// @notice Get balances for both tokens in hook and pool (helper to reduce stack depth)
    /// @return curveTokenBalanceInHook Balance of curve token in hook
    /// @return curveTokenBalanceInPool Sum of curve tokens in all active slug positions
    /// @return collateralTokenBalanceInHook Balance of collateral token in hook
    /// @return collateralTokenBalanceInPool Sum of collateral tokens in all active slug positions
    function _getHookBalances(PR_ISlugCoverageManager coverageManager)
        internal
        view
        returns (
            uint curveTokenBalanceInHook,
            uint curveTokenBalanceInPool,
            uint collateralTokenBalanceInHook,
            uint collateralTokenBalanceInPool
        )
    {
        try _clmmHook.tokenConfig() returns (
            bool isToken0, address collateralTokenAddr, address curveTokenAddr
        ) {
            // Get balances in hook
            curveTokenBalanceInHook =
                IERC20(curveTokenAddr).balanceOf(address(_clmmHook));
            collateralTokenBalanceInHook =
                IERC20(collateralTokenAddr).balanceOf(address(_clmmHook));

            // Get balances in pool = sum of tokens in all active slug positions
            (uint totalToken0, uint totalToken1) =
                _sumTokensInSlugs(coverageManager);

            // Map token0/token1 to curve/collateral based on isToken0
            if (isToken0) {
                curveTokenBalanceInPool = totalToken0;
                collateralTokenBalanceInPool = totalToken1;
            } else {
                curveTokenBalanceInPool = totalToken1;
                collateralTokenBalanceInPool = totalToken0;
            }
        } catch {
            // If tokenConfig fails, try to get just curve token
            try _clmmHook.token() returns (IERC20 curveToken) {
                curveTokenBalanceInHook =
                    curveToken.balanceOf(address(_clmmHook));
            } catch {
                // Return zeros if both fail
            }
        }
    }

    /// @notice Calculate curve token price in terms of collateral
    /// @dev Price = how much collateral needed to buy 1 curve token
    ///      If curve token is token0: price = token1/token0
    ///      If curve token is token1: price = token0/token1 = 1/(token1/token0)
    function _calculateCurveTokenPrice(uint160 sqrtPriceX96)
        internal
        view
        returns (uint)
    {
        // Avoid division by zero
        if (sqrtPriceX96 == 0) {
            return type(uint).max;
        }

        // Calculate token1/token0 from sqrtPriceX96
        // price = (sqrtPriceX96 / Q96)^2
        // Use FullMath to avoid overflow in intermediate calculations
        uint Q96 = 2 ** 96;
        uint Q96Squared = Q96 * Q96; // 2^192, fits in uint256

        // Check for overflow: sqrtPriceX96^2 can exceed uint256 if sqrtPriceX96 > 2^128
        // sqrtPriceX96 is uint160, so max value is 2^160 - 1
        // (2^160 - 1)^2 = 2^320 - 2^161 + 1, which exceeds uint256 (2^256 - 1)
        // We need to use FullMath.mulDiv to handle this safely

        uint sqrtPriceUint = uint(sqrtPriceX96);

        // Check if sqrtPriceX96^2 would overflow
        // If sqrtPriceX96 > sqrt(type(uint256).max), then sqrtPriceX96^2 > type(uint256).max
        // sqrt(type(uint256).max) ≈ 2^128
        uint maxSafeSqrtPrice = 2 ** 128;

        uint priceToken1OverToken0;
        if (sqrtPriceUint > maxSafeSqrtPrice) {
            // Use FullMath to avoid overflow: multiply numerator first, then divide
            // price = (sqrtPriceX96^2 * 1e18) / Q96^2
            // Since sqrtPriceX96^2 might overflow, we rearrange:
            // price = (sqrtPriceX96 / Q96)^2 * 1e18
            // But we still need to be careful. Use FullMath.mulDiv for safety.
            // For very large values, return max price to avoid overflow
            priceToken1OverToken0 = type(uint).max;
        } else {
            // Safe to calculate directly
            uint sqrtPriceSquared = sqrtPriceUint * sqrtPriceUint;
            // Check for overflow in multiplication with 1e18
            if (sqrtPriceSquared > type(uint).max / 1e18) {
                priceToken1OverToken0 = type(uint).max;
            } else {
                priceToken1OverToken0 = (sqrtPriceSquared * 1e18) / Q96Squared;
            }
        }

        // Get isToken0 from hook
        bool isToken0 = _clmmHook.getTokenConfig().isToken0;

        if (isToken0) {
            // Curve token is token0, collateral is token1
            // Price = token1/token0 (how much token1 needed for 1 token0)
            return priceToken1OverToken0;
        } else {
            // Curve token is token1, collateral is token0
            // Price = token0/token1 = 1/(token1/token0) (how much token0 needed for 1 token1)
            // To avoid division, we calculate: (Q96^2 * 1e18) / (sqrtPriceX96^2)
            // Check for overflow in Q96Squared * 1e18
            if (Q96Squared > type(uint).max / 1e18) {
                return type(uint).max;
            }

            uint numerator = Q96Squared * 1e18;

            // Calculate sqrtPriceSquared with overflow protection
            uint sqrtPriceSquared;
            if (sqrtPriceUint > maxSafeSqrtPrice) {
                // If sqrtPriceX96 is too large, return max price
                return type(uint).max;
            } else {
                sqrtPriceSquared = sqrtPriceUint * sqrtPriceUint;
            }

            // Avoid division by zero (already checked at start, but double-check)
            if (sqrtPriceSquared == 0) {
                return type(uint).max;
            }

            return numerator / sqrtPriceSquared;
        }
    }

    /// @notice Pad decimals to fixed width for display
    function _padDecimals(uint num, uint width)
        internal
        view
        returns (string memory)
    {
        string memory str = "";
        uint temp = num;
        for (uint i = 0; i < width; i++) {
            if (temp == 0 && i > 0) {
                str = string.concat("0", str);
            } else {
                str = string.concat(vm.toString(temp % 10), str);
                temp = temp / 10;
            }
        }
        return str;
    }

    // Header methods - each returns 4 columns (or less for the last part)
    function _buildProgressionHeaderPart1()
        internal
        pure
        returns (string memory)
    {
        return "Swap Number,Current Tick,Price (1 collateral -> curve),Last Purchase Value,";
    }

    function _buildProgressionHeaderPart2()
        internal
        pure
        returns (string memory)
    {
        return "Tokens Received,Total Tokens Sold,Graduation Progress (%),Curve Token Balance In Hook,";
    }

    function _buildProgressionHeaderPart3()
        internal
        pure
        returns (string memory)
    {
        return "Curve Token Balance In Pool,Collateral Token Balance In Hook,Collateral Token Balance In Pool,Curve Token Balance In Slug Position Manager,";
    }

    function _buildProgressionHeaderPart4()
        internal
        pure
        returns (string memory)
    {
        return "Collateral Token Balance In Slug Position Manager,Has Graduated,Protocol Fee Collected,Treasury Balance,";
    }

    function _buildProgressionHeaderPart5()
        internal
        pure
        returns (string memory)
    {
        return "Total Proceeds\n";
    }

    // Content methods - each returns 4 columns (or less for the last part)
    function _buildProgressionRowPart1(ProgressionRow memory row)
        internal
        view
        returns (string memory)
    {
        return string.concat(
            vm.toString(_swapNumber),
            ",",
            vm.toString(row.tick),
            ",",
            vm.toString(row.price),
            ",",
            vm.toString(row.purchaseAmount),
            ","
        );
    }

    function _buildProgressionRowPart2(ProgressionRow memory row)
        internal
        view
        returns (string memory)
    {
        return string.concat(
            vm.toString(row.tokensReceived),
            ",",
            vm.toString(row.totalTokensSold),
            ",",
            vm.toString(row.graduationProgress / 100),
            ".",
            vm.toString(row.graduationProgress % 100),
            ",",
            vm.toString(row.curveTokenBalanceInHook),
            ","
        );
    }

    function _buildProgressionRowPart3(ProgressionRow memory row)
        internal
        view
        returns (string memory)
    {
        return string.concat(
            vm.toString(row.curveTokenBalanceInPool),
            ",",
            vm.toString(row.collateralTokenBalanceInHook),
            ",",
            vm.toString(row.collateralTokenBalanceInPool),
            ",",
            vm.toString(row.curveTokenBalanceInLiquidityOperator),
            ","
        );
    }

    function _buildProgressionRowPart4(ProgressionRow memory row)
        internal
        view
        returns (string memory)
    {
        return string.concat(
            vm.toString(row.collateralTokenBalanceInLiquidityOperator),
            ",",
            row.hasGraduated ? "true" : "false",
            ",",
            vm.toString(row.protocolFeeCollected),
            ",",
            vm.toString(row.treasuryBalance),
            ","
        );
    }

    function _buildProgressionRowPart5(ProgressionRow memory row)
        internal
        view
        returns (string memory)
    {
        return string.concat(vm.toString(row.totalProceeds), "\n");
    }

    function _writeCSVHeader(string memory filename) internal {
        _ensureSimulationActualDirs();

        string memory header = string.concat(
            _buildProgressionHeaderPart1(),
            _buildProgressionHeaderPart2(),
            _buildProgressionHeaderPart3(),
            _buildProgressionHeaderPart4(),
            _buildProgressionHeaderPart5()
        );
        vm.writeFile(filename, header);
    }

    function _ensureSimulationActualDirs() internal {
        // `writeFile()` fails if parent directories don't exist.
        // `createDir()` is effectively idempotent in practice, but we still guard with try/catch
        // so the call doesn't break on platforms/environments where the directory already exists.
        try vm.createDir("simulation/actual", true) {} catch {}
        try vm.createDir("simulation/actual/changes", true) {} catch {}
    }

    function _writeProgressionRow(ProgressionRow memory row) internal {
        string memory filename = "simulation/actual/progression_actual.csv";

        string memory line = string.concat(
            _buildProgressionRowPart1(row),
            _buildProgressionRowPart2(row),
            _buildProgressionRowPart3(row),
            _buildProgressionRowPart4(row),
            _buildProgressionRowPart5(row)
        );
        vm.writeFile(filename, string.concat(vm.readFile(filename), line));
    }

    function _writeChangeHeader(
        string memory filename,
        int24 currentTick,
        bool isToken0
    ) internal {
        // Write context information as comments at the top
        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            _clmmHook.slugCoverageManager().rebalancingConfig();
        uint24 slugRangeWidth = rebalCfg.slugRangeWidth;
        int24 tickSpacing = int24(uint24(_poolKey.tickSpacing));

        int24 expectedUpperLower;
        int24 expectedUpperUpper;
        if (isToken0) {
            expectedUpperLower = currentTick + tickSpacing;
            expectedUpperUpper = expectedUpperLower + int24(slugRangeWidth);
        } else {
            expectedUpperUpper = currentTick - tickSpacing;
            expectedUpperLower = expectedUpperUpper - int24(slugRangeWidth);
        }

        string memory context = string.concat(
            "# Context Information\n",
            "# Current Tick: ",
            vm.toString(currentTick),
            "\n",
            "# isToken0: ",
            isToken0 ? "true" : "false",
            "\n",
            "# Expected Upper Slug Position: [",
            vm.toString(expectedUpperLower),
            ", ",
            vm.toString(expectedUpperUpper),
            "]\n",
            "# WARNING: Slugs that contain currentTick are problematic when isToken0=true\n",
            "#\n"
        );

        string memory header = string.concat(
            context,
            "Slug ID,Range lower,Range upper,Liquidity,Token0Amount,Token1Amount,Status,",
            "Contains CurrentTick\n"
        );
        vm.writeFile(filename, header);
    }

    function _padNumber(uint num, uint length)
        internal
        view
        returns (string memory)
    {
        string memory str = vm.toString(num);
        while (bytes(str).length < length) {
            str = string.concat("0", str);
        }
        return str;
    }

    /// @notice Decode WrappedError to extract the underlying error
    /// @dev WrappedError(address target, bytes4 selector, bytes reason, bytes details)
    function _decodeWrappedError(bytes memory lowLevelData)
        internal
        view
        returns (bool, string memory)
    {
        // Skip selector (4 bytes) and decode WrappedError
        if (lowLevelData.length < 4) {
            return (false, "WrappedError:InvalidData");
        }

        // Decode the error parameters
        // Create a new bytes array without the selector
        bytes memory errorData = new bytes(lowLevelData.length - 4);
        for (uint i = 4; i < lowLevelData.length; i++) {
            errorData[i - 4] = lowLevelData[i];
        }

        (
            address target,
            bytes4 innerSelector,
            bytes memory reason,
            bytes memory details
        ) = abi.decode(errorData, (address, bytes4, bytes, bytes));

        // Try to decode the inner error from reason bytes
        string memory errorMsg = _extractInnerError(innerSelector, reason);

        // Build comprehensive error message
        string memory targetStr = _addressToString(target);
        string memory selectorStr =
            string.concat("0x", _bytes4ToHex(innerSelector));

        string memory fullError = string.concat(
            "WrappedError(target:",
            targetStr,
            ", selector:",
            selectorStr,
            ", error:",
            errorMsg,
            ")"
        );

        return (false, fullError);
    }

    /// @notice Extract readable error message from inner error selector and reason bytes
    function _extractInnerError(bytes4 selector, bytes memory reason)
        internal
        view
        returns (string memory)
    {
        // Check for common error selectors
        if (selector == bytes4(0x7c9c6e8f)) {
            return "PriceLimitAlreadyExceeded";
        }
        if (selector == bytes4(0xa9e35b2f)) {
            // HookCallFailed()
            return "HookCallFailed";
        }
        if (selector == bytes4(0xe6535977)) {
            // PositionMintFailed() - from LiquidityOperator
            // This error occurs when minting a position fails
            // Common causes: insufficient balance, pool not initialized, invalid parameters
            return "PositionMintFailed";
        }
        if (selector == bytes4(0x5090d6c6)) {
            // AlreadyUnlocked() - from IPoolManager
            // This error occurs when trying to unlock an already unlocked pool
            // Usually indicates a reentrancy or nested call issue
            return "AlreadyUnlocked";
        }
        if (selector == bytes4(0x0ca968d8)) {
            // NotApproved(address) - typically from Permit2 or token approvals
            // This error occurs when trying to use tokens without proper approval
            if (reason.length >= 32) {
                address notApproved;
                assembly {
                    notApproved := mload(add(reason, 32))
                }
                string memory addrStr = _addressToString(notApproved);
                return string.concat("NotApproved(", addrStr, ")");
            }
            return "NotApproved";
        }
        if (selector == bytes4(0x31e30ad0)) {
            // MaximumAmountExceeded(uint128,uint128) - from PositionManager
            // This error occurs when the amount used exceeds the maximum allowed
            if (reason.length >= 64) {
                uint128 used;
                uint128 max;
                assembly {
                    used := mload(add(reason, 32))
                    max := mload(add(reason, 64))
                }
                return string.concat(
                    "MaximumAmountExceeded(used:",
                    vm.toString(used),
                    ", max:",
                    vm.toString(max),
                    ")"
                );
            }
            return "MaximumAmountExceeded";
        }
        if (selector == bytes4(0xb47b2fb1)) {
            // afterSwap(address,(address,address,uint24,int24,address),(bool,int256,uint160),int256,bytes)
            // This is likely a hook error from afterSwap callback
            // The error signature suggests it's a custom error from the hook
            // Try to decode if possible, otherwise return descriptive message
            if (reason.length > 0) {
                // The error might contain nested error information
                // For now, return a descriptive message with attempt to decode nested error
                if (reason.length >= 4) {
                    bytes4 nestedSelector = bytes4(reason);
                    // Recursively try to decode nested error
                    bytes memory nestedReason = new bytes(reason.length - 4);
                    for (uint i = 4; i < reason.length; i++) {
                        nestedReason[i - 4] = reason[i];
                    }
                    string memory nestedError =
                        _extractInnerError(nestedSelector, nestedReason);
                    return string.concat(
                        "HookAfterSwapError(nested:", nestedError, ")"
                    );
                }
                return "HookAfterSwapError";
            }
            return "HookAfterSwapError(no details)";
        }
        if (selector == bytes4(0x08c379a0)) {
            // Error(string)
            if (reason.length > 0) {
                (string memory reasonStr) = abi.decode(reason, (string));
                return reasonStr;
            }
        }
        if (selector == bytes4(0x4e487b71)) {
            // Panic(uint256)
            if (reason.length >= 32) {
                uint panicCode;
                assembly {
                    panicCode := mload(add(reason, 32))
                }
                return string.concat("Panic(", vm.toString(panicCode), ")");
            }
        }
        if (selector == bytes4(0x90bfb865)) {
            return "WrappedError(nested)";
        }

        // If we can't decode, return the selector
        return string.concat("0x", _bytes4ToHex(selector));
    }

    /// @notice Convert address to string (simplified version)
    function _addressToString(address addr)
        internal
        view
        returns (string memory)
    {
        bytes memory data = abi.encodePacked(addr);
        bytes memory hexChars = "0123456789abcdef";
        bytes memory result = new bytes(42);
        result[0] = "0";
        result[1] = "x";
        for (uint i = 0; i < 20; i++) {
            result[i * 2 + 2] = hexChars[uint8(data[i]) >> 4];
            result[i * 2 + 3] = hexChars[uint8(data[i]) & 0x0f];
        }
        return string(result);
    }

    /// @notice Convert bytes4 to hex string for error debugging
    function _bytes4ToHex(bytes4 data) internal view returns (string memory) {
        bytes memory hexChars = "0123456789abcdef";
        bytes memory result = new bytes(8);
        for (uint i = 0; i < 4; i++) {
            result[i * 2] = hexChars[uint8(data[i]) >> 4];
            result[i * 2 + 1] = hexChars[uint8(data[i]) & 0x0f];
        }
        return string(result);
    }

    /// @notice Ensure initial slugs are seeded before simulation
    /// @dev This is CRITICAL - without initial liquidity, any swap will hit PriceLimitAlreadyExceeded
    function _startInitialSeeding() internal {
        console.log("\n  Checking if slugs need seeding...");

        _clearCSVFiles();

        PR_ISlugCoverageManager coverageManager =
            PR_ISlugCoverageManager(address(_clmmHook.slugCoverageManager()));
        VM_IHook_CLMM.BondingCurveState memory preSeedState =
            _clmmHook.getState();

        _seedInitialLiquidity();

        // Initialize CSV files
        string memory progressionFile =
            "simulation/actual/progression_actual.csv";
        _writeCSVHeader(progressionFile);

        console.log("Starting simulation...");
        console.log("  Pool ID:", vm.toString(PoolId.unwrap(_poolId)));

        // Capture and log initial state
        // If seeding failed, the error is already stored in _seedingAllocationError
        _logInitialState();
    }

    /// @notice Seed initial liquidity slugs if not already seeded
    /// @dev This is CRITICAL - without initial liquidity, any swap will hit PriceLimitAlreadyExceeded
    function _seedInitialLiquidity() internal {
        console.log("  Seeding initial liquidity...");

        // Check if already seeded
        VM_IHook_CLMM.BondingCurveState memory initialState =
            _clmmHook.getState();
        PR_ISlugCoverageManager coverageManager =
            _clmmHook.slugCoverageManager();

        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            _clmmHook.slugCoverageManager().rebalancingConfig();
        uint maxSupply = rebalCfg.maxSupply;

        IERC20 curveToken = _clmmHook.token();
        address hookAddr = address(_clmmHook);

        // Mint and transfer tokens
        uint currentBalance = curveToken.balanceOf(hookAddr);

        if (currentBalance < maxSupply) {
            uint needed = maxSupply - currentBalance;
            vm.startBroadcast();
            ERC20Mock(address(curveToken)).mint(deployer, needed);
            vm.stopBroadcast();
            vm.startBroadcast();
            curveToken.transfer(hookAddr, needed);
            vm.stopBroadcast();
        }

        // Seed slugs and capture bootstrap events
        vm.recordLogs();
        vm.startBroadcast();
        _clmmHook.seedInitialSlugs();
        vm.stopBroadcast();
    }

    /// @notice Decode reason bytes to a readable string
    /// @dev Tries to decode as Error(string) first, then InvalidTick(int24), then returns selector or hex representation
    function _decodeReasonBytes(bytes memory reason)
        internal
        view
        returns (string memory)
    {
        if (reason.length == 0) {
            return "empty";
        }

        // Try to decode as Error(string) - selector 0x08c379a0
        if (reason.length >= 4) {
            bytes4 selector = bytes4(reason);

            // Check for InvalidTick(int24) - selector 0x8b86327a
            if (selector == bytes4(0x8b86327a)) {
                // InvalidTick(int24) format: selector (4 bytes) + tick (32 bytes, padded)
                if (reason.length >= 36) {
                    int24 tick;
                    assembly {
                        tick := mload(add(reason, 36))
                    }
                    return
                        string.concat("InvalidTick(", _int24ToString(tick), ")");
                }
                return "InvalidTick(?)";
            }

            if (selector == bytes4(0x08c379a0)) {
                // Error(string) - skip selector and decode
                // Error(string) format: selector (4 bytes) + offset (32 bytes) + length (32 bytes) + string data
                if (reason.length >= 68) {
                    // Extract string length (at offset 0x24 = 36 bytes from start, but we skip 4 bytes selector)
                    uint stringLength;
                    assembly {
                        stringLength := mload(add(reason, 0x24))
                    }
                    // Check if we have enough data
                    if (
                        reason.length >= 68 + stringLength
                            && stringLength <= 256
                    ) {
                        // Extract string data (starts at offset 0x44 = 68 bytes from start)
                        bytes memory stringData = new bytes(stringLength);
                        for (uint i = 0; i < stringLength && i < 256; i++) {
                            if (68 + i < reason.length) {
                                stringData[i] = reason[68 + i];
                            }
                        }
                        // Convert bytes to string
                        return string(stringData);
                    }
                }
            }

            // If it's a custom error, return the selector
            if (reason.length == 4) {
                return string.concat("0x", _bytes4ToHex(selector));
            }

            // For longer data, try to extract selector and show it
            return string.concat("0x", _bytes4ToHex(selector), "...");
        }

        // Fallback: return hex representation of first few bytes
        uint len = reason.length < 32 ? reason.length : 32;
        bytes memory hexChars = "0123456789abcdef";
        bytes memory result = new bytes(len * 2 + 2);
        result[0] = "0";
        result[1] = "x";
        for (uint i = 0; i < len; i++) {
            result[i * 2 + 2] = hexChars[uint8(reason[i]) >> 4];
            result[i * 2 + 3] = hexChars[uint8(reason[i]) & 0x0f];
        }
        if (reason.length > 32) {
            return string.concat(string(result), "...");
        }
        return string(result);
    }

    /// @notice Convert uint to string (helper)
    function _uintToString(uint value) internal view returns (string memory) {
        if (value == 0) return "0";
        uint temp = value;
        uint digits;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits--;
            buffer[digits] = bytes1(uint8(48 + value % 10));
            value /= 10;
        }
        return string(buffer);
    }

    /// @notice Convert int24 to string (helper)
    function _int24ToString(int24 value) internal view returns (string memory) {
        if (value == 0) return "0";
        bool negative = value < 0;
        uint absValue = uint(uint24(negative ? -value : value));
        string memory absStr = _uintToString(absValue);
        return negative ? string.concat("-", absStr) : absStr;
    }

    /// @notice Get next purchase number from existing CSV
    function _reloadPurchaseNumber() internal {
        try vm.readFile("simulation/actual/progression_actual.csv") returns (
            string memory content
        ) {
            // Count lines (excluding header)
            bytes memory contentBytes = bytes(content);
            uint lineCount = 0;
            for (uint i = 0; i < contentBytes.length; i++) {
                if (contentBytes[i] == "\n") {
                    lineCount++;
                }
            }
            // Subtract 1 for header, return next number
            _swapNumber = lineCount > 0 ? lineCount : 1;
        } catch {
            // File doesn't exist, start from 1
            _swapNumber = 1;
        }
    }

    function _clearCSVFiles() internal {
        _ensureSimulationActualDirs();

        vm.writeFile("simulation/actual/progression_actual.csv", "");

        string memory dir = "simulation/actual/changes";
        try vm.readDir(dir) returns (VmSafe.DirEntry[] memory entries) {
            for (uint i = 0; i < entries.length; i++) {
                if (bytes(entries[i].errorMessage).length != 0) continue;
                if (entries[i].isDir) continue;

                // `readDir()` can return different path shapes across platforms (basename, relative, or host paths).
                // Always normalize to the filename under `dir`.
                string memory fileName = _basename(entries[i].path);
                if (bytes(fileName).length == 0) continue;

                string memory path = string.concat(dir, "/", fileName);
                if (vm.isFile(path)) {
                    vm.removeFile(path);
                }
            }
        } catch {
            // Directory doesn't exist, nothing to clear
        }
    }

    function _basename(string memory fullPath)
        internal
        pure
        returns (string memory)
    {
        bytes memory b = bytes(fullPath);
        if (b.length == 0) return "";

        uint lastSep = type(uint).max;
        for (uint i = 0; i < b.length; i++) {
            if (b[i] == "/" || b[i] == "\\") {
                lastSep = i;
            }
        }

        if (lastSep == type(uint).max) return fullPath;
        if (lastSep + 1 >= b.length) return "";

        uint len = b.length - (lastSep + 1);
        bytes memory out = new bytes(len);
        for (uint j = 0; j < len; j++) {
            out[j] = b[lastSep + 1 + j];
        }
        return string(out);
    }

    /// @notice Get a human-readable label for an address
    /// @dev Returns known addresses with their labels
    function _getAddressLabel(address addr)
        internal
        view
        returns (string memory)
    {
        // Check against known addresses
        if (addr == address(_clmmHook)) {
            return "Hook";
        }

        try PR_SlugCoverageManager(address(_clmmHook.slugCoverageManager()))
            .liquidityOperator() returns (
            PR_IV4LiquidityOperator liquidityOperator
        ) {
            if (addr == address(liquidityOperator)) {
                return "LiquidityOperator";
            }
        } catch {}

        try _clmmHook.slugCoverageManager() returns (
            PR_ISlugCoverageManager slugCoverageManager
        ) {
            if (addr == address(slugCoverageManager)) {
                return "SlugCoverageManager";
            }
        } catch {}

        if (addr == deployer) {
            return "Deployer";
        }

        if (addr == address(PERMIT2)) {
            return "Permit2";
        }

        if (addr == routerAddress) {
            return "UniversalRouter";
        }

        if (addr == poolManager) {
            return "PoolManager";
        }

        try _clmmHook.feeConfig() returns (uint24, address treasury) {
            if (addr == treasury) {
                return "Treasury";
            }
        } catch {}

        return "";
    }

    /// @notice Calculates the purchase amount as a fraction of graduation supply,
    ///         so each swap represents a consistent portion of the curve regardless of starting price.
    function _calculatePurchaseAmount() internal view returns (uint) {
        uint targetTokenSells =
            PR_IGraduationRangeManager(_clmmHook.graduationRangeManager())
        .graduationConfig()
        .targetTokenSells;
        // Each purchase = targetTokenSells / 1000, giving ~0.1% of curve per swap
        return targetTokenSells / 1000;
    }

    function _executePurchases(uint numPurchases)
        public
        returns (bool shouldStop)
    {
        uint purchaseAmount = _calculatePurchaseAmount();
        console.log(
            "  Purchase amount per swap:", purchaseAmount / 1e18, "tokens"
        );

        for (uint i = 1; i <= numPurchases && !shouldStop; i++) {
            shouldStop = _executePurchaseOfCurveAmount(purchaseAmount);
            if (shouldStop) {
                console.log("  [INFO] Stopping at swap:", _swapNumber);
                break;
            }
            vm.warp(block.timestamp + 1);
        }
        return shouldStop;
    }

    function _executeSales(uint numSales) public returns (bool shouldStop) {
        uint purchaseAmount = _calculatePurchaseAmount();

        for (uint i = 1; i <= numSales && !shouldStop; i++) {
            shouldStop = _executeSale(purchaseAmount);
            if (shouldStop) {
                console.log("  [INFO] Stopping at swap:", _swapNumber);
                break;
            }
            vm.warp(block.timestamp + 1);
        }
        return shouldStop;
    }

    function _getAllSlugInStructArray() internal view returns (uint[] memory) {
        PR_ISlugCoverageManager coverageManager =
            PR_ISlugCoverageManager(address(_clmmHook.slugCoverageManager()));

        return coverageManager.getSlugTokenIds();
    }

    function _getLiquiditySlug(uint24 slugIndex)
        internal
        view
        returns (LiquiditySlug memory liquiditySlug)
    {
        PR_ISlugCoverageManager coverageManager = PR_ISlugCoverageManager(
            address(_clmmHook.slugCoverageManager())
        );

        uint tokenId = coverageManager.getSlugTokenId(slugIndex);
        PositionInfo info =
            IPositionManager(positionManagerAddress).positionInfo(tokenId);
        int24 tickLower = info.tickLower();
        int24 tickUpper = info.tickUpper();

        return
            _getLiquiditySlugFromTokenIdAndRange(tokenId, tickLower, tickUpper);
    }

    function _getLiquiditySlugFromTokenIdAndRange(
        uint tokenId,
        int24 tickLower,
        int24 tickUpper
    ) internal view returns (LiquiditySlug memory liquiditySlug) {
        liquiditySlug.tokenId = tokenId;
        liquiditySlug.tickLower = tickLower;
        liquiditySlug.tickUpper = tickUpper;

        // Position key uses PositionManager as owner (see PositionManager._getLiquidity)
        bytes32 positionId = Position.calculatePositionKey(
            positionManagerAddress,
            liquiditySlug.tickLower,
            liquiditySlug.tickUpper,
            bytes32(liquiditySlug.tokenId)
        );

        liquiditySlug.liquidity = StateLibrary.getPositionLiquidity(
            IPoolManager(_clmmHook.poolManager()), _poolId, positionId
        );

        (uint160 sqrtPriceX96,,,) = StateLibrary.getSlot0(
            IPoolManager(_clmmHook.poolManager()), _poolId
        );
        uint160 sqrtPriceLower =
            TickMath.getSqrtPriceAtTick(liquiditySlug.tickLower);
        uint160 sqrtPriceUpper =
            TickMath.getSqrtPriceAtTick(liquiditySlug.tickUpper);

        (liquiditySlug.token0Amount, liquiditySlug.token1Amount) =
            LiquidityAmounts.getAmountsForLiquidity(
                sqrtPriceX96,
                sqrtPriceLower,
                sqrtPriceUpper,
                liquiditySlug.liquidity
            );
    }

    function _printAllSlugs() internal {
        // Get current tick for debug info
        (, int24 currentTick,,) = StateLibrary.getSlot0(
            IPoolManager(_clmmHook.poolManager()), _poolId
        );
        (bool isToken0,,) = _clmmHook.tokenConfig();

        PR_ISlugCoverageManager coverageManager =
            PR_ISlugCoverageManager(address(_clmmHook.slugCoverageManager()));

        // Get all active slugs directly from the activeSlugs array
        // This includes bootstrap and all other slugs
        uint slugCount = coverageManager.getSlugCount();

        // Logs removed - slug info available in CSV change files
        // console2.log("=== Writing slugs to change file ===");
        // console2.log("Total active slugs:");
        // console2.logUint(activeSlugTokenIds.length);

        console.log(
            "TokenId,TickLower,TickUpper,Liquidity,Token0Amount,Token1Amount,Contains CurrentTick"
        );
        // Iterate over all active slugs
        for (uint24 i = 0; i < slugCount; i++) {
            LiquiditySlug memory slug = _getLiquiditySlug(i);

            bool containsCurrentTick =
                slug.tickLower <= currentTick && slug.tickUpper >= currentTick;

            console.log(
                string.concat(
                    vm.toString(slug.tokenId),
                    ",",
                    vm.toString(slug.tickLower),
                    ",",
                    vm.toString(slug.tickUpper),
                    ",",
                    vm.toString(slug.liquidity),
                    ",",
                    vm.toString(slug.token0Amount),
                    ",",
                    vm.toString(slug.token1Amount),
                    ",",
                    containsCurrentTick ? "YES" : "NO"
                )
            );
        }
    }
}
