// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {console} from "forge-std/console.sol";
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";

// Uniswap V4
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";

// Orchestrator
import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Modules
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";
import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {VM_HookWrapper} from "@vm/wrapper/VM_HookWrapper.sol";
import {WF_IHookClmm} from "@wf/interfaces/WF_IHookClmm.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

// External - Uniswap V4
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {
    IPositionManager
} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {HookMiner} from "lib/v4-periphery/src/utils/HookMiner.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";

/**
 * @title DeployUniswapV4Hook
 * @notice Pure deployment script for UniswapV4 Hook workflow
 * @dev Deploys the workflow and saves addresses to a JSON file
 */
contract DeployUniswapV4Hook is MosaicScript, MetadataCollection {
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;

    // Uniswap V4 Addresses
    address private poolManager = helperConfig.getUniswapV4PoolManager();
    address private positionManagerAddress =
        helperConfig.getUniswapV4PositionManager();

    CP_IWorkflowCoordinator public orchestratorInstance;

    bool STOP_FOR_ANALYSIS = false;

    int24 private constantTickSpacing = 60; // uniswap default tick spacing

    // config
    uint private initialPriceE18 = 5e17;
    uint private targetGraduationPrice = 1.2e18;
    uint24 private slugRangeWidth = 120;
    uint private maxSupply = 1_000_000_000 * 1e18;
    uint8 private slugsAhead = 30;
    uint private targetTokenSells = 997_000_000 * 1e18;
    uint24 private protocolFeeBps = 200;
    address private treasury =
        address(0x1111111111111111111111111111111111111111);

    function run() external {
        console.log("\n========================================");
        console.log("UniswapV4 Hook - Deployment");
        console.log("========================================\n");

        _loadDeploymentInfoFromJson();

        console.log("  Initial price (e18):", initialPriceE18);
        console.log("  Target graduation price:", targetGraduationPrice);
        console.log("  Slug range width:", slugRangeWidth);
        console.log("  Max supply:", maxSupply);
        console.log("  Slugs ahead:", slugsAhead);

        vm.startBroadcast();
        // Create two fictional tokens
        ERC20Mock tokenA = new ERC20Mock("Token A", "TKNA");
        ERC20Mock tokenB = new ERC20Mock("Token B", "TKNB");
        vm.stopBroadcast();

        bool isToken0 = address(tokenA) < address(tokenB);
        console.log("  Is token0:", isToken0);

        WF_IHookClmm hookClmmFactory = _getHookClmmFactory();
        int24 startingTick = hookClmmFactory.getTickAtPrice(
            initialPriceE18, isToken0, constantTickSpacing
        );
        console.log("  Starting tick (aligned to spacing):", int(startingTick));

        uint160 initialSqrtPriceX96 = TickMath.getSqrtPriceAtTick(startingTick);
        console.log("  Initial sqrt price X96:", initialSqrtPriceX96);

        _createWorkflowWithUniswapV4HookFactory(
            hookClmmFactory, tokenA, tokenB, startingTick, isToken0
        );

        // Step 2: Deploy and initialize hook pool
        console.log("\nStep 2: Deploying and initializing hook pool...");
        (PoolKey memory poolKey, VM_IHook_Base moduleHook) =
            _deployAndInitializeHookPool(initialSqrtPriceX96);

        VM_Hook_CLMM clmmHook = VM_Hook_CLMM(address(moduleHook));

        console.log("  Orchestrator:", address(orchestratorInstance));
        console.log("  FundingManager (Hook):", address(clmmHook));
        (,, address curveTokenAddr) = clmmHook.tokenConfig();
        (, address collateralTokenAddr,) = clmmHook.tokenConfig();
        console.log("  Curve Token:", curveTokenAddr);
        console.log("  Collateral Token:", collateralTokenAddr);

        // Step 3: Pool Configuration
        console.log("\nStep 3: Pool Configuration");
        console.log("  Currency0:", Currency.unwrap(poolKey.currency0));
        console.log("  Currency1:", Currency.unwrap(poolKey.currency1));
        console.log("  Fee:", poolKey.fee);
        console.log("  TickSpacing:", uint(int(poolKey.tickSpacing)));
        console.log("  Hooks:", address(poolKey.hooks));

        PoolId poolId = poolKey.toId();
        console.log("  PoolId:", vm.toString(PoolId.unwrap(poolId)));

        console.log("\n========================================");
        console.log("Deployment Complete!");
        console.log("========================================");
    }

    /// @notice Create a new workflow using the WF_HookClmm factory
    function _createWorkflowWithUniswapV4HookFactory(
        WF_IHookClmm hookClmmFactory_,
        ERC20Mock curveToken,
        ERC20Mock collateralToken,
        int24 startingTick_,
        bool isToken0_
    ) internal {
        WF_IHookClmm.HookClmmWorkflowConfig memory config =
            _buildHookClmmWorkflowConfig(
                curveToken,
                _buildHookClmmTickGeometryConfig(
                    hookClmmFactory_, startingTick_, isToken0_
                ),
                _buildHookClmmFeeConfig(),
                _buildHookClmmTokenConfig(
                    isToken0_, address(curveToken), address(collateralToken)
                ),
                _buildHookClmmRebalancingConfig()
            );

        if (STOP_FOR_ANALYSIS) {
            revert(
                "DeployUniswapV4Hook: STOP_FOR_ANALYSIS - set STOP_FOR_ANALYSIS to false to deploy"
            );
        }

        vm.startBroadcast();
        address orchestrator = hookClmmFactory_.createHookClmmWorkflow(config);
        orchestratorInstance = CP_IWorkflowCoordinator(orchestrator);
        vm.stopBroadcast();
    }

    function _buildHookClmmWorkflowConfig(
        ERC20Mock curveToken_,
        VM_IHook_CLMM.TickGeometryConfig memory tickGeometryConfig_,
        VM_IHook_CLMM.FeeConfig memory feeConfig_,
        VM_IHook_CLMM.TokenConfig memory tokenConfig_,
        PR_ISlugCoverageManager.RebalancingConfig memory rebalancingConfig_
    ) internal view returns (WF_IHookClmm.HookClmmWorkflowConfig memory) {
        return WF_IHookClmm.HookClmmWorkflowConfig({
            curveToken: curveToken_,
            poolManager: IPoolManager(poolManager),
            tickGeometryConfig: tickGeometryConfig_,
            feeConfig: feeConfig_,
            tokenConfig: tokenConfig_,
            creator: deployer,
            positionManager: IPositionManager(positionManagerAddress),
            rebalancingConfig: rebalancingConfig_,
            graduationConfig: PR_IGraduationRangeManager.GraduationConfig({
                targetTokenSells: targetTokenSells,
                targetPrice: targetGraduationPrice
            })
        });
    }

    function _getHookClmmFactory() internal view returns (WF_IHookClmm) {
        address factoryOrchestrator = _findLatestOrchestratorWithInterface(
            type(WF_IHookClmm).interfaceId
        );
        require(factoryOrchestrator != address(0), "No Hook CLMM Factory found");
        console.log("Found Factory Orchestrator:", factoryOrchestrator);

        address hookClmmFactoryAddr = L_DependencyReceiver.findModuleByInterface(
            CP_IWorkflowCoordinator(factoryOrchestrator),
            type(WF_IHookClmm).interfaceId
        );
        require(
            hookClmmFactoryAddr != address(0),
            "No Hook CLMM Factory module found in Orchestrator"
        );
        console.log("Found Factory Module:", hookClmmFactoryAddr);
        return WF_IHookClmm(hookClmmFactoryAddr);
    }

    /// @notice Gamma is the tick range to graduation; rounded up to a multiple of slugRangeWidth_.
    function _computeHookClmmGammaFromTargetPrice(
        WF_IHookClmm hookClmmFactory_,
        int24 startingTick_,
        bool isToken0_
    ) internal view returns (uint24) {
        int24 tickAtCurveEnd = hookClmmFactory_.getTickAtPrice(
            targetGraduationPrice, isToken0_, constantTickSpacing
        );
        console.log("  Tick at curve end:", int(tickAtCurveEnd));

        int diff = int(tickAtCurveEnd) - int(startingTick_);
        uint absDiff = diff >= 0 ? uint(diff) : uint(-diff);
        require(absDiff <= type(uint24).max, "Diff out of uint24 range");
        // Round up to next multiple of slugRangeWidth so curve has whole slugs
        uint gammaRoundedUp = slugRangeWidth == 0
            ? absDiff
            : ((absDiff + slugRangeWidth - 1) / slugRangeWidth) * slugRangeWidth;
        require(gammaRoundedUp <= type(uint24).max, "Gamma out of uint24 range");
        return uint24(gammaRoundedUp + (slugRangeWidth * 6));
    }

    function _buildHookClmmTickGeometryConfig(
        WF_IHookClmm hookClmmFactory_,
        int24 startingTick_,
        bool isToken0_
    ) internal view returns (VM_IHook_CLMM.TickGeometryConfig memory) {
        uint24 gamma = _computeHookClmmGammaFromTargetPrice(
            hookClmmFactory_, startingTick_, isToken0_
        );
        console.log("  Gamma:", gamma);

        return VM_IHook_CLMM.TickGeometryConfig({
            startingTick: startingTick_, gamma: gamma
        });
    }

    function _buildHookClmmRebalancingConfig()
        internal
        view
        returns (PR_ISlugCoverageManager.RebalancingConfig memory)
    {
        return PR_ISlugCoverageManager.RebalancingConfig({
            slugRangeWidth: slugRangeWidth,
            slugsAhead: slugsAhead,
            maxSupply: maxSupply
        });
    }

    function _buildHookClmmFeeConfig()
        internal
        view
        returns (VM_IHook_CLMM.FeeConfig memory)
    {
        return VM_IHook_CLMM.FeeConfig({
            protocolFeeBps: protocolFeeBps, treasury: treasury
        });
    }

    function _buildHookClmmTokenConfig(
        bool isToken0_,
        address curveToken_,
        address collateralToken_
    ) internal pure returns (VM_IHook_CLMM.TokenConfig memory) {
        return VM_IHook_CLMM.TokenConfig({
            isToken0: isToken0_,
            curveToken: curveToken_,
            collateralToken: collateralToken_
        });
    }

    function _deployAndInitializeHookPool(uint160 initialSqrtPriceX96)
        internal
        returns (PoolKey memory poolKey, VM_IHook_Base moduleHook)
    {
        moduleHook = VM_IHook_Base(
            address(orchestratorInstance.fundingManager())
        );

        VM_HookWrapper hookWrapper = _createVM_HookWrapper(moduleHook);
        _setupHook(moduleHook, hookWrapper);
        poolKey = _createPoolKey(moduleHook, hookWrapper);
        _initializePool(poolKey, initialSqrtPriceX96);

        // Set poolKey in SlugCoverageManager after pool initialization
        _setPoolKeyInSlugCoverageManager(moduleHook, poolKey);
    }

    function _createVM_HookWrapper(VM_IHook_Base moduleHook)
        internal
        returns (VM_HookWrapper hookWrapper)
    {
        uint160 flags = uint160(
            Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG
                | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG | Hooks.BEFORE_SWAP_FLAG
                | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG | Hooks.AFTER_SWAP_FLAG
                | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG
        );

        bytes memory constructorArgs = abi.encode(
            IPoolManager(poolManager),
            moduleHook,
            proxyDeployments["CP_TransactionRelay"]
        );

        (address expectedHookAddress, bytes32 salt) = HookMiner.find(
            0x4e59b44847b379578588920cA78FbF26c0B4956C, // CREATE2_FACTORY
            flags,
            type(VM_HookWrapper).creationCode,
            constructorArgs
        );

        vm.startBroadcast();
        hookWrapper = new VM_HookWrapper{salt: salt}(
            IPoolManager(poolManager),
            moduleHook,
            proxyDeployments["CP_TransactionRelay"]
        );
        vm.stopBroadcast();

        require(
            expectedHookAddress == address(hookWrapper),
            "Hook wrapper address mismatch"
        );
    }

    function _setupHook(VM_IHook_Base moduleHook, VM_HookWrapper hookWrapper)
        internal
    {
        _supplyDependencies(address(orchestratorInstance));

        VM_Hook_CLMM clmmHook = VM_Hook_CLMM(address(moduleHook));

        vm.startBroadcast();
        clmmHook.initPermittedCaller(address(hookWrapper));
        clmmHook.setAuthorizedLiquidityManager(positionManagerAddress);
        vm.stopBroadcast();
    }

    function _createPoolKey(
        VM_IHook_Base moduleHook,
        VM_HookWrapper hookWrapper
    ) internal view returns (PoolKey memory poolKey) {
        VM_Hook_CLMM clmmHook = VM_Hook_CLMM(address(moduleHook));
        (bool isToken0, address collateralToken, address curveToken) =
            clmmHook.tokenConfig();
        address token0 = isToken0 ? curveToken : collateralToken;
        address token1 = isToken0 ? collateralToken : curveToken;

        poolKey = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: 0,
            tickSpacing: 60,
            hooks: hookWrapper
        });
    }

    function _initializePool(
        PoolKey memory poolKey,
        uint160 initialSqrtPriceX96
    ) internal {
        IPoolManager poolManagerInstance = IPoolManager(poolManager);
        PoolId poolId = poolKey.toId();
        bool poolInitialized = false;

        vm.startBroadcast();
        try poolManagerInstance.initialize(
            poolKey, initialSqrtPriceX96
        ) returns (
            int24 tick
        ) {
            console.log("Pool initialized with tick:", tick);
            poolInitialized = true;
        } catch (bytes memory reason) {
            (uint160 sqrtPriceX96, int24 tick,,) =
                poolManagerInstance.getSlot0(poolId);
            if (sqrtPriceX96 != 0) {
                console.log("Pool already initialized with tick:", tick);
                poolInitialized = true;
            } else {
                console.log("Pool initialization failed");
                console.logBytes(reason);
                revert("Failed to initialize pool");
            }
        }
        vm.stopBroadcast();

        require(poolInitialized, "Pool must be initialized");
    }

    /// @notice Set poolKey and hook in SlugCoverageManager after pool initialization
    /// @dev This must be called after the pool is initialized, as poolKey is needed for slug operations
    function _setPoolKeyInSlugCoverageManager(
        VM_IHook_Base moduleHook,
        PoolKey memory poolKey
    ) internal {
        VM_Hook_CLMM clmmHook = VM_Hook_CLMM(address(moduleHook));

        vm.startBroadcast();
        clmmHook.slugCoverageManager()
            .setPoolKeyAndHook(poolKey, address(clmmHook));
        vm.stopBroadcast();

        console.log("PoolKey and Hook set in SlugCoverageManager");
    }
}

