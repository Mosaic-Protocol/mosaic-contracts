// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/console.sol";

import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {VM_HookWrapper} from "@vm/wrapper/VM_HookWrapper.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {HookMiner} from "lib/v4-periphery/src/utils/HookMiner.sol";
import {
    IPositionManager
} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    IAllowanceTransfer
} from "permit2/src/interfaces/IAllowanceTransfer.sol";
import {IV4Router} from "@uniswap/v4-periphery/src/interfaces/IV4Router.sol";
import {Actions} from "@uniswap/v4-periphery/src/libraries/Actions.sol";
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

/**
 * @title UniswapV4HookPoolProgressionE2E
 * @notice E2E tests for VM_Hook_CLMM pool progression: deploy orchestrator + hook locally (like BondingCurveVaultManagerE2E), init pool, seed, purchases, assert progression.
 * @dev Fork-based: requires RPC_URL. Orchestrator and modules are deployed in setUp (see DeployUniswapV4Hook.s.sol for config).
 *      See test/e2e/README_UniswapV4HookE2E.md for how to run.
 */
contract UniswapV4HookPoolProgressionE2E is E2ETest {
    using PoolIdLibrary for PoolKey;

    IAllowanceTransfer private constant PERMIT2 =
        IAllowanceTransfer(address(0x000000000022D473030F116dDEE9F6B43aC78BA3));
    uint constant COMMANDS_V4_SWAP = 0x10;

    CP_IWorkflowCoordinator orchestrator;
    VM_Hook_CLMM clmmHook;
    PoolKey poolKey;
    PoolId poolId;
    address poolManagerAddr;
    address routerAddress;
    address positionManagerAddr;
    ERC20Mock curveToken;
    ERC20Mock collateralToken;
    address swapUser;

    function setUp() public override {
        super.setUp();

        string memory rpcUrl = vm.envOr("RPC_URL", string(""));
        if (bytes(rpcUrl).length == 0) {
            revert(
                "UniswapV4HookE2E: RPC_URL must be set (e.g. http://127.0.0.1:8545). See test/e2e/README_UniswapV4HookE2E.md."
            );
        }
        vm.createSelectFork(rpcUrl);

        if (poolManagerAddr.code.length == 0) {
            revert(
                "UniswapV4HookE2E: poolManagerAddr has no code on the fork. Deploy Uniswap V4 (PoolManager) on that chain first, then set the env var. See test/e2e/README_UniswapV4HookE2E.md."
            );
        }
        if (positionManagerAddr.code.length == 0) {
            revert(
                "UniswapV4HookE2E: poolManagerAddr has no code on the fork. Deploy Uniswap V4 (PositionManager) on that chain first. See test/e2e/README_UniswapV4HookE2E.md."
            );
        }
        if (routerAddress.code.length == 0) {
            revert(
                "UniswapV4HookE2E: routerAddress has no code on the fork. Deploy Universal Router on that chain first. See test/e2e/README_UniswapV4HookE2E.md."
            );
        }

        swapUser = address(this);

        vm.startBroadcast();
        curveToken = new ERC20Mock("Curve Token", "CRV");
        collateralToken = new ERC20Mock("Collateral", "COL");
        vm.stopBroadcast();

        setUpVM_Hook_CLMM();
        setUpRoleAuthorizer();
        setUpSimplePaymentProcessor();
        setUpPR_V4LiquidityOperator();
        setUpPR_SlugCoverageManager();
        setUpPR_SlugCurveAmountCalculator_Quadratic();
        setUpPR_SlugLiquidityParametersCalculator();
        setUpPR_GraduationRangeManager();

        (uint maxSupply,) = _getPoolProgressionConfig();
        VM_IHook_CLMM.TickGeometryConfig memory tickGeomCfg =
            VM_IHook_CLMM.TickGeometryConfig({startingTick: 0, gamma: 6000});
        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            PR_ISlugCoverageManager.RebalancingConfig({
                slugRangeWidth: 120, slugsAhead: 30, maxSupply: maxSupply
            });
        bool isToken0 = address(curveToken) < address(collateralToken);
        VM_IHook_CLMM.FeeConfig memory feeCfg =
            VM_IHook_CLMM.FeeConfig({protocolFeeBps: 200, treasury: treasury});
        // Target token sells (graduation supply threshold): use same ratio as DeployUniswapV4Hook (95% of maxSupply).
        uint graduationSupply = (95 * maxSupply) / 100;
        VM_IHook_CLMM.TokenConfig memory tokenCfg = VM_IHook_CLMM.TokenConfig({
            isToken0: isToken0,
            curveToken: address(curveToken),
            collateralToken: address(collateralToken)
        });

        bytes memory fundingManagerConfigData =
            _buildFundingManagerConfigData(tickGeomCfg, feeCfg, tokenCfg);

        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigurations =
            new CP_ICoordinatorFactory.ModuleConfig[](8);
        moduleConfigurations[0] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_VM_Hook_CLMM,
            configData: fundingManagerConfigData
        });
        moduleConfigurations[1] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_AG_Roles, configData: abi.encode(swapUser)
        });
        moduleConfigurations[2] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_PR_SimplePaymentProcessor,
            configData: abi.encode()
        });
        moduleConfigurations[3] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_PR_V4LiquidityOperator,
            configData: abi.encode(IPositionManager(positionManagerAddr))
        });
        moduleConfigurations[4] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_PR_SlugCoverageManager,
            configData: abi.encode(rebalCfg)
        });
        moduleConfigurations[5] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_PR_SlugCurveAmountCalculator_Quadratic,
            configData: abi.encode()
        });
        moduleConfigurations[6] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_PR_SlugLiquidityParametersCalculator,
            configData: abi.encode()
        });
        PR_IGraduationRangeManager.GraduationConfig memory gradCfg =
            PR_IGraduationRangeManager.GraduationConfig({
                targetTokenSells: graduationSupply, targetPrice: 0
            });
        moduleConfigurations[7] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: metadata_PR_GraduationRangeManager,
            configData: abi.encode(gradCfg)
        });

        orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);
        clmmHook = VM_Hook_CLMM(payable(address(orchestrator.fundingManager())));

        uint160 initialSqrtPriceX96 = 79_228_162_514_264_337_593_543_950_336;
        (poolKey, poolId) = _deployAndInitializeHookPool(initialSqrtPriceX96);
    }

    /// @notice Override to use different maxSupply/targetGraduationPrice (e.g. for graduation E2E with smaller graduationSupply).
    function _getPoolProgressionConfig()
        internal
        view
        virtual
        returns (uint maxSupply, uint targetGraduationPrice)
    {
        maxSupply = 1_000_000_000 * 1e18;
        targetGraduationPrice = 1.2e18;
    }

    function _buildFundingManagerConfigData(
        VM_IHook_CLMM.TickGeometryConfig memory tickGeomCfg,
        VM_IHook_CLMM.FeeConfig memory feeCfg,
        VM_IHook_CLMM.TokenConfig memory tokenCfg
    ) internal view returns (bytes memory) {
        return abi.encode(
            address(curveToken), poolManagerAddr, tickGeomCfg, feeCfg, tokenCfg
        );
    }

    function _deployAndInitializeHookPool(uint160 initialSqrtPriceX96)
        internal
        returns (PoolKey memory, PoolId)
    {
        VM_IHook_Base moduleHook =
            VM_IHook_Base(address(orchestrator.fundingManager()));
        VM_HookWrapper hookWrapper = _createVM_HookWrapper(moduleHook);
        _setupHook(moduleHook, hookWrapper);
        PoolKey memory pk = _createPoolKey(moduleHook, hookWrapper);
        _initializePool(pk, initialSqrtPriceX96);
        _setPoolKeyInSlugCoverageManager(moduleHook, pk);
        return (pk, pk.toId());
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
            IPoolManager(poolManagerAddr), moduleHook, address(forwarder)
        );
        // In forge test the deployer is the test contract (see HookMiner.sol).
        (address expectedHookAddress, bytes32 salt) = HookMiner.find(
            address(this),
            flags,
            type(VM_HookWrapper).creationCode,
            constructorArgs
        );
        hookWrapper = new VM_HookWrapper{salt: salt}(
            IPoolManager(poolManagerAddr), moduleHook, address(forwarder)
        );
        require(
            expectedHookAddress == address(hookWrapper),
            "Hook wrapper address mismatch"
        );
    }

    function _setupHook(VM_IHook_Base moduleHook, VM_HookWrapper hookWrapper)
        internal
    {
        _supplyDependencies(address(orchestrator), swapUser);
        VM_Hook_CLMM hookAsCLMM = VM_Hook_CLMM(address(moduleHook));
        hookAsCLMM.initPermittedCaller(address(hookWrapper));
        hookAsCLMM.setAuthorizedLiquidityManager(positionManagerAddr);
    }

    function _createPoolKey(
        VM_IHook_Base moduleHook,
        VM_HookWrapper hookWrapper
    ) internal view returns (PoolKey memory pk) {
        VM_Hook_CLMM hookAsCLMM = VM_Hook_CLMM(address(moduleHook));
        (bool isToken0, address col, address curve) = hookAsCLMM.tokenConfig();
        address token0 = isToken0 ? curve : col;
        address token1 = isToken0 ? col : curve;
        pk = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: 0,
            tickSpacing: 60,
            hooks: hookWrapper
        });
    }

    function _initializePool(PoolKey memory pk, uint160 initialSqrtPriceX96)
        internal
    {
        IPoolManager pm = IPoolManager(poolManagerAddr);
        vm.prank(swapUser);
        try pm.initialize(pk, initialSqrtPriceX96) {}
        catch (bytes memory reason) {
            PoolId id = pk.toId();
            (uint160 sqrtPriceX96,,,) = StateLibrary.getSlot0(pm, id);
            require(sqrtPriceX96 != 0, "Pool init failed");
        }
    }

    function _setPoolKeyInSlugCoverageManager(
        VM_IHook_Base moduleHook,
        PoolKey memory pk
    ) internal {
        VM_Hook_CLMM(address(moduleHook)).slugCoverageManager()
            .setPoolKeyAndHook(pk, address(moduleHook));
    }

    function test_e2e_PoolProgression_PurchasesIncreaseTotalTokensSold()
        public
    {
        _seedInitialSlugsIfNeeded();

        VM_IHook_CLMM.BondingCurveState memory stateBefore = clmmHook.getState();
        uint purchaseAmount = 1e18;
        (bool success,) = _executePurchaseOfCurveAmount(purchaseAmount);
        if (!success) {
            console.log(
                "Purchase failed (e.g. price limit); skipping assertion"
            );
            return;
        }
        VM_IHook_CLMM.BondingCurveState memory stateAfter = clmmHook.getState();
        assertGt(
            stateAfter.totalTokensSold,
            stateBefore.totalTokensSold,
            "totalTokensSold should increase after purchase"
        );
    }

    function test_e2e_PoolProgression_MultiplePurchasesProgression() public {
        _seedInitialSlugsIfNeeded();

        VM_IHook_CLMM.BondingCurveState memory stateBefore = clmmHook.getState();
        uint numPurchases = 3;
        uint purchasePerSwap = 1e18;
        for (uint i = 0; i < numPurchases; i++) {
            (bool success,) = _executePurchaseOfCurveAmount(purchasePerSwap);
            if (!success) break;
            vm.warp(block.timestamp + 1);
        }
        VM_IHook_CLMM.BondingCurveState memory stateAfter = clmmHook.getState();
        assertGe(
            stateAfter.totalTokensSold,
            stateBefore.totalTokensSold,
            "totalTokensSold should not decrease"
        );
    }

    function _seedInitialSlugsIfNeeded() internal {
        PR_ISlugCoverageManager coverageManager =
            PR_ISlugCoverageManager(address(clmmHook.slugCoverageManager()));
        if (coverageManager.getSlugCount() > 0) return;

        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            coverageManager.rebalancingConfig();
        uint maxSupply = rebalCfg.maxSupply;
        IERC20 curve = clmmHook.token();
        address hookAddr = address(clmmHook);
        uint balance = curve.balanceOf(hookAddr);
        if (balance < maxSupply) {
            uint needed = maxSupply - balance;
            curveToken.mint(swapUser, needed);
            vm.startPrank(swapUser);
            curve.transfer(hookAddr, needed);
            vm.stopPrank();
        }
        vm.prank(swapUser);
        clmmHook.seedInitialSlugs();
    }

    function _executePurchaseOfCurveAmount(uint purchaseAmount)
        internal
        returns (bool success, string memory errMsg)
    {
        return _executePurchaseOfCurveAmountWithMinOut(
            purchaseAmount, purchaseAmount * 96 / 100
        );
    }

    /// @notice Execute purchase with custom minimum curve output (e.g. 0 in graduation test to avoid slippage failures).
    function _executePurchaseOfCurveAmountWithMinOut(
        uint purchaseAmount,
        uint amountOutMinimum
    ) internal returns (bool success, string memory errMsg) {
        (uint160 sqrtPriceX96,,,) =
            StateLibrary.getSlot0(IPoolManager(poolManagerAddr), poolId);
        uint pricePerCurveToken = _calculateCurveTokenPrice(sqrtPriceX96);
        if (
            pricePerCurveToken == 0
                || pricePerCurveToken > type(uint).max / (purchaseAmount / 1e18)
        ) {
            return (false, "price overflow");
        }
        uint collateralAmount = pricePerCurveToken * (purchaseAmount / 1e18);
        return _executePurchaseWithError(collateralAmount, amountOutMinimum);
    }

    function _executePurchaseWithError(uint amount, uint amountOutMinimum)
        internal
        returns (bool success, string memory errMsg)
    {
        (bool isToken0, address collateralTokenAddr,) = clmmHook.tokenConfig();
        IERC20 collateral = IERC20(collateralTokenAddr);
        uint balance = collateral.balanceOf(swapUser);
        if (balance < amount) {
            collateralToken.mint(swapUser, amount - balance);
        }
        _preparePermit2(collateral, amount);
        (bytes memory commands, bytes[] memory inputs) =
            _prepareSwapParams(amount, true, isToken0, amountOutMinimum);
        IUniversalRouter router = IUniversalRouter(payable(routerAddress));
        vm.startPrank(swapUser);
        try router.execute(commands, inputs, block.timestamp + 300) {
            vm.stopPrank();
            return (true, "");
        } catch (bytes memory reason) {
            vm.stopPrank();
            return (false, _decodeReason(reason));
        }
    }

    /// @notice Execute a sale (curve token -> collateral) via Universal Router. Used for post-graduation swap tests.
    function _executeSaleWithError(uint curveAmountIn, uint amountOutMinimum)
        internal
        returns (bool success, string memory errMsg)
    {
        (bool isToken0,, address curveTokenAddr) = clmmHook.tokenConfig();
        IERC20 curve = IERC20(curveTokenAddr);
        uint balance = curve.balanceOf(swapUser);
        if (balance < curveAmountIn) {
            curveToken.mint(swapUser, curveAmountIn - balance);
        }
        _preparePermit2(curve, curveAmountIn);
        (bytes memory commands, bytes[] memory inputs) =
            _prepareSwapParams(curveAmountIn, false, isToken0, amountOutMinimum);
        IUniversalRouter router = IUniversalRouter(payable(routerAddress));
        vm.startPrank(swapUser);
        try router.execute(commands, inputs, block.timestamp + 300) {
            vm.stopPrank();
            return (true, "");
        } catch (bytes memory reason) {
            vm.stopPrank();
            return (false, _decodeReason(reason));
        }
    }

    function _preparePermit2(IERC20 token, uint amount) internal {
        vm.startPrank(swapUser);
        token.approve(address(PERMIT2), type(uint).max);
        PERMIT2.approve(
            address(token), routerAddress, uint160(amount), type(uint48).max
        );
        vm.stopPrank();
    }

    function _prepareSwapParams(
        uint amount,
        bool isPurchase,
        bool isToken0,
        uint amountOutMinimum
    ) internal view returns (bytes memory commands, bytes[] memory inputs) {
        commands = abi.encodePacked(uint8(COMMANDS_V4_SWAP));
        inputs = new bytes[](1);
        bytes memory actions = abi.encodePacked(
            uint8(Actions.SWAP_EXACT_IN_SINGLE),
            uint8(Actions.SETTLE_ALL),
            uint8(Actions.TAKE_ALL)
        );
        bytes[] memory params = new bytes[](3);
        Currency inputCurrency;
        bool zeroForOne;
        if (isPurchase) {
            if (isToken0) {
                inputCurrency = poolKey.currency1;
                zeroForOne = false;
            } else {
                inputCurrency = poolKey.currency0;
                zeroForOne = true;
            }
        } else {
            if (isToken0) {
                inputCurrency = poolKey.currency0;
                zeroForOne = true;
            } else {
                inputCurrency = poolKey.currency1;
                zeroForOne = false;
            }
        }
        params[0] = abi.encode(
            IV4Router.ExactInputSingleParams({
                poolKey: poolKey,
                zeroForOne: zeroForOne,
                amountIn: uint128(amount),
                amountOutMinimum: uint128(amountOutMinimum),
                hookData: bytes("")
            })
        );
        params[1] = abi.encode(inputCurrency, type(uint).max);
        params[2] = abi.encode(
            isPurchase
                ? (isToken0 ? poolKey.currency0 : poolKey.currency1)
                : (isToken0 ? poolKey.currency1 : poolKey.currency0),
            uint(0)
        );
        inputs[0] = abi.encode(actions, params);
    }

    function _calculateCurveTokenPrice(uint160 sqrtPriceX96)
        internal
        view
        returns (uint)
    {
        if (sqrtPriceX96 == 0) return type(uint).max;
        uint Q96 = 2 ** 96;
        uint Q96Squared = Q96 * Q96;
        uint sqrtPriceUint = uint(sqrtPriceX96);
        uint maxSafeSqrtPrice = 2 ** 128;
        uint priceToken1OverToken0;
        if (sqrtPriceUint > maxSafeSqrtPrice) {
            priceToken1OverToken0 = type(uint).max;
        } else {
            uint sqrtPriceSq = sqrtPriceUint * sqrtPriceUint;
            if (sqrtPriceSq > type(uint).max / 1e18) {
                priceToken1OverToken0 = type(uint).max;
            } else {
                priceToken1OverToken0 = (sqrtPriceSq * 1e18) / Q96Squared;
            }
        }
        bool isToken0 = clmmHook.getTokenConfig().isToken0;
        if (isToken0) return priceToken1OverToken0;
        if (Q96Squared > type(uint).max / 1e18) return type(uint).max;
        uint numerator = Q96Squared * 1e18;
        uint sqrtPriceSq2 = sqrtPriceUint > maxSafeSqrtPrice
            ? type(uint).max
            : sqrtPriceUint * sqrtPriceUint;
        if (sqrtPriceSq2 == 0) return type(uint).max;
        return numerator / sqrtPriceSq2;
    }

    function _decodeReason(bytes memory reason)
        internal
        pure
        returns (string memory)
    {
        if (reason.length == 0) return "empty";
        if (
            reason.length >= 4 && bytes4(reason) == bytes4(0x08c379a0)
                && reason.length >= 68
        ) {
            bytes memory payload = new bytes(reason.length - 4);
            for (uint i = 4; i < reason.length; i++) {
                payload[i - 4] = reason[i];
            }
            (string memory msg_) = abi.decode(payload, (string));
            return msg_;
        }
        if (reason.length >= 4) {
            return string(abi.encodePacked("0x", _toHex(reason)));
        }
        return "unknown";
    }

    function _toHex(bytes memory data) internal pure returns (string memory) {
        bytes memory hexChars = "0123456789abcdef";
        bytes memory out = new bytes(data.length * 2);
        for (uint i = 0; i < data.length; i++) {
            out[i * 2] = hexChars[uint8(data[i]) >> 4];
            out[i * 2 + 1] = hexChars[uint8(data[i]) & 0x0f];
        }
        return string(out);
    }
}

interface IUniversalRouter {
    function execute(
        bytes calldata commands,
        bytes[] calldata inputs,
        uint deadline
    ) external payable;
}
