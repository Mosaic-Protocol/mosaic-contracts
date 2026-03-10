// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {VM_HookWrapper} from "@vm/wrapper/VM_HookWrapper.sol";
import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {VM_IHook_BaseMock} from "@mocks/vault-management/VM_IHook_BaseMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    ModifyLiquidityParams,
    SwapParams
} from "v4-core/types/PoolOperation.sol";
import {BalanceDelta, toBalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {
    BeforeSwapDelta,
    toBeforeSwapDelta
} from "v4-core/types/BeforeSwapDelta.sol";
import {BeforeSwapDeltaLibrary} from "v4-core/types/BeforeSwapDelta.sol";

/* Test VM_HookWrapper
    ├── Given constructor(poolManager_, hook_, trustedForwarder_) is called
    │   └── When the function is called
    │       └── Then it should set hook and poolManager immutables
    ├── Given beforeInitialize(sender, key, sqrtPriceX96) is called
    │   ├── And the caller is not the PoolManager
    │   │   └── When the function is called
    │   │       └── Then it should revert NotPoolManager
    │   └── And the caller is the PoolManager
    │       └── When the function is called
    │           └── Then it should return the hook's selector
    ├── Given other hook methods (afterInitialize, beforeAddLiquidity, etc.) are called
    │   ├── And the caller is not the PoolManager
    │   │   └── When the function is called
    │   │       └── Then it should revert NotPoolManager
    │   └── And the caller is the PoolManager
    │       └── When the function is called
    │           └── Then it should forward to hook and return hook result
    ├── Given beforeSwap(sender, key, params, hookData) is called
    │   ├── And the caller is not the PoolManager
    │   │   └── When the function is called
    │   │       └── Then it should revert NotPoolManager
    │   ├── And the caller is the PoolManager and hook returns specifiedDelta 0
    │   │   └── When the function is called
    │   │       └── Then it should return hook result without fee logic
    │   ├── And the caller is the PoolManager and hook returns specifiedDelta > 0 and treasury set
    │   │   └── When poolManager.take succeeds (or is mocked)
    │   │       └── Then it should return hook delta and accumulate fees
    │   └── And the caller is the PoolManager and hook returns specifiedDelta > 0
    │       └── When poolManager.take reverts
    │           └── Then it should return zero delta (no fee charged)
    └── Given accumulatedFees is read
        └── When the function is called
            └── Then it should return the accumulated fee amount
*/
contract VM_HookWrapper_Test is Test {
    VM_HookWrapper wrapper;

    address poolManagerAddr;
    VM_IHook_BaseMock hookMock;
    address trustedForwarder;

    PoolKey poolKey;
    SwapParams swapParams;

    function setUp() public {
        poolManagerAddr = makeAddr("poolManager");
        hookMock = new VM_IHook_BaseMock();
        trustedForwarder = makeAddr("forwarder");

        wrapper = new VM_HookWrapper(
            IPoolManager(poolManagerAddr),
            VM_IHook_Base(address(hookMock)),
            trustedForwarder
        );

        poolKey = PoolKey({
            currency0: Currency.wrap(address(1)),
            currency1: Currency.wrap(address(2)),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(wrapper))
        });
        swapParams = SwapParams({
            amountSpecified: -1e18, sqrtPriceLimitX96: 0, zeroForOne: true
        });
    }

    //--------------------------------------------------------------------------
    // Tests: Constructor

    function testConstructor_setsHookAndPoolManager() public view {
        assertEq(address(wrapper.hook()), address(hookMock));
        assertEq(address(wrapper.poolManager()), poolManagerAddr);
    }

    //--------------------------------------------------------------------------
    // Tests: onlyPoolManager modifier - beforeInitialize

    function testExternalBeforeInitialize_revertsGivenCallerNotPoolManager()
        public
    {
        vm.prank(makeAddr("random"));
        vm.expectRevert(VM_HookWrapper.NotPoolManager.selector);
        wrapper.beforeInitialize(address(this), poolKey, 1);
    }

    function testExternalBeforeInitialize_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        vm.prank(poolManagerAddr);
        bytes4 selector = wrapper.beforeInitialize(address(this), poolKey, 1);
        assertEq(selector, hookMock.beforeInitialize.selector);
    }

    //--------------------------------------------------------------------------
    // Tests: Forwarding - afterInitialize, beforeAddLiquidity, etc.

    function testExternalAfterInitialize_revertsGivenCallerNotPoolManager()
        public
    {
        vm.prank(makeAddr("random"));
        vm.expectRevert(VM_HookWrapper.NotPoolManager.selector);
        wrapper.afterInitialize(address(this), poolKey, 1, 0);
    }

    function testExternalAfterInitialize_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        vm.prank(poolManagerAddr);
        bytes4 selector = wrapper.afterInitialize(address(this), poolKey, 1, 0);
        assertEq(selector, hookMock.afterInitialize.selector);
    }

    function testExternalBeforeAddLiquidity_revertsGivenCallerNotPoolManager()
        public
    {
        ModifyLiquidityParams memory params;
        vm.prank(makeAddr("random"));
        vm.expectRevert(VM_HookWrapper.NotPoolManager.selector);
        wrapper.beforeAddLiquidity(address(this), poolKey, params, "");
    }

    function testExternalBeforeAddLiquidity_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        ModifyLiquidityParams memory params;
        vm.prank(poolManagerAddr);
        bytes4 selector =
            wrapper.beforeAddLiquidity(address(this), poolKey, params, "");
        assertEq(selector, hookMock.beforeAddLiquidity.selector);
    }

    function testExternalBeforeRemoveLiquidity_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        ModifyLiquidityParams memory params;
        vm.prank(poolManagerAddr);
        bytes4 selector =
            wrapper.beforeRemoveLiquidity(address(this), poolKey, params, "");
        assertEq(selector, hookMock.beforeRemoveLiquidity.selector);
    }

    function testExternalAfterAddLiquidity_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        ModifyLiquidityParams memory params;
        vm.prank(poolManagerAddr);
        (bytes4 selector,) = wrapper.afterAddLiquidity(
            address(this),
            poolKey,
            params,
            toBalanceDelta(0, 0),
            toBalanceDelta(0, 0),
            ""
        );
        assertEq(selector, hookMock.afterAddLiquidity.selector);
    }

    function testExternalAfterRemoveLiquidity_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        ModifyLiquidityParams memory params;
        vm.prank(poolManagerAddr);
        (bytes4 selector,) = wrapper.afterRemoveLiquidity(
            address(this),
            poolKey,
            params,
            toBalanceDelta(0, 0),
            toBalanceDelta(0, 0),
            ""
        );
        assertEq(selector, hookMock.afterRemoveLiquidity.selector);
    }

    function testExternalBeforeSwap_revertsGivenCallerNotPoolManager() public {
        vm.prank(makeAddr("random"));
        vm.expectRevert(VM_HookWrapper.NotPoolManager.selector);
        wrapper.beforeSwap(address(this), poolKey, swapParams, "");
    }

    function testExternalBeforeSwap_returnsHookResultGivenSpecifiedDeltaZero()
        public
    {
        hookMock.setBeforeSwapDelta(0, 0, 0);
        vm.prank(poolManagerAddr);
        (bytes4 selector, BeforeSwapDelta delta, uint24 feeOverride) =
            wrapper.beforeSwap(address(this), poolKey, swapParams, "");
        assertEq(selector, hookMock.beforeSwap.selector);
        assertEq(BeforeSwapDeltaLibrary.getSpecifiedDelta(delta), 0);
        assertEq(feeOverride, 0);
    }

    function testExternalBeforeSwap_returnsZeroDeltaGivenSpecifiedDeltaPositiveAndTakeReverts()
        public
    {
        hookMock.setBeforeSwapDelta(int128(int(100e18)), 0, 0);
        hookMock.setTreasury(makeAddr("treasury"));
        vm.mockCallRevert(
            poolManagerAddr,
            abi.encodeWithSelector(IPoolManager.take.selector),
            "take failed"
        );
        vm.prank(poolManagerAddr);
        (bytes4 selector, BeforeSwapDelta delta, uint24 feeOverride) =
            wrapper.beforeSwap(address(this), poolKey, swapParams, "");
        assertEq(selector, hookMock.beforeSwap.selector);
        assertEq(BeforeSwapDeltaLibrary.getSpecifiedDelta(delta), 0);
        assertEq(BeforeSwapDeltaLibrary.getUnspecifiedDelta(delta), 0);
        assertEq(feeOverride, 0);
    }

    function testExternalBeforeSwap_returnsHookDeltaAndIncrementsAccumulatedFeesGivenTakeSucceeds()
        public
    {
        uint feeAmount = 100e18;
        hookMock.setBeforeSwapDelta(int128(int(feeAmount)), 0, 0);
        address treasuryAddr = makeAddr("treasury");
        hookMock.setTreasury(treasuryAddr);
        // Use non-precompile address for currency0 so balanceOf/transfer don't hit ECRecover
        address token0 = makeAddr("token0");
        poolKey.currency0 = Currency.wrap(token0);
        // Partial calldata match: any take(currency, to, amount) on poolManager
        vm.mockCall(
            poolManagerAddr,
            abi.encodeWithSelector(IPoolManager.take.selector),
            ""
        );
        // Wrapper calls feeToken.balanceOf(address(this)) after take(); mock to return 0
        vm.mockCall(
            token0,
            abi.encodeWithSelector(IERC20.balanceOf.selector, address(wrapper)),
            abi.encode(uint(0))
        );
        vm.prank(poolManagerAddr);
        (bytes4 selector, BeforeSwapDelta delta,) =
            wrapper.beforeSwap(address(this), poolKey, swapParams, "");
        assertEq(selector, hookMock.beforeSwap.selector);
        assertEq(
            BeforeSwapDeltaLibrary.getSpecifiedDelta(delta),
            int128(int(feeAmount))
        );
        assertEq(wrapper.accumulatedFees(), feeAmount);
    }

    /// @dev Covers beforeSwap path: take() success + balance > 0 + transfer to treasury (156-161)
    function testExternalBeforeSwap_transfersFeeToTreasuryGivenTakeSucceedsAndWrapperHasBalance()
        public
    {
        ERC20Mock feeToken = new ERC20Mock("Fee", "FEE", 18);
        feeToken.mint(address(wrapper), 100e18);
        uint feeAmount = 50e18;
        hookMock.setBeforeSwapDelta(int128(int(feeAmount)), 0, 0);
        address treasuryAddr = makeAddr("treasury");
        hookMock.setTreasury(treasuryAddr);
        poolKey.currency0 = Currency.wrap(address(feeToken));
        vm.mockCall(
            poolManagerAddr,
            abi.encodeWithSelector(IPoolManager.take.selector),
            ""
        );
        vm.prank(poolManagerAddr);
        (bytes4 selector, BeforeSwapDelta delta,) =
            wrapper.beforeSwap(address(this), poolKey, swapParams, "");
        assertEq(selector, hookMock.beforeSwap.selector);
        assertEq(
            BeforeSwapDeltaLibrary.getSpecifiedDelta(delta),
            int128(int(feeAmount))
        );
        assertEq(wrapper.accumulatedFees(), feeAmount);
        assertEq(feeToken.balanceOf(treasuryAddr), feeAmount);
        assertEq(feeToken.balanceOf(address(wrapper)), 50e18);
    }

    function testExternalAfterSwap_revertsGivenCallerNotPoolManager() public {
        vm.prank(makeAddr("random"));
        vm.expectRevert(VM_HookWrapper.NotPoolManager.selector);
        wrapper.afterSwap(
            address(this), poolKey, swapParams, toBalanceDelta(0, 0), ""
        );
    }

    function testExternalAfterSwap_returnsHookResultGivenCallerIsPoolManager()
        public
    {
        vm.prank(poolManagerAddr);
        (bytes4 selector, int128 delta) = wrapper.afterSwap(
            address(this), poolKey, swapParams, toBalanceDelta(0, 0), ""
        );
        assertEq(selector, hookMock.afterSwap.selector);
        assertEq(delta, 0);
    }

    function testExternalBeforeDonate_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        vm.prank(poolManagerAddr);
        bytes4 selector = wrapper.beforeDonate(address(this), poolKey, 0, 0, "");
        assertEq(selector, hookMock.beforeDonate.selector);
    }

    function testExternalAfterDonate_returnsHookSelectorGivenCallerIsPoolManager()
        public
    {
        vm.prank(poolManagerAddr);
        bytes4 selector = wrapper.afterDonate(address(this), poolKey, 0, 0, "");
        assertEq(selector, hookMock.afterDonate.selector);
    }

    /// @dev Covers onlyPoolManager revert path (line 35 branch)
    function testExternalBeforeDonate_revertsGivenCallerNotPoolManager()
        public
    {
        vm.prank(makeAddr("random"));
        vm.expectRevert(VM_HookWrapper.NotPoolManager.selector);
        wrapper.beforeDonate(address(this), poolKey, 0, 0, "");
    }

    //--------------------------------------------------------------------------
    // Tests: accumulatedFees

    function testAccumulatedFees_returnsZeroGivenNoFeesCollected() public view {
        assertEq(wrapper.accumulatedFees(), 0);
    }
}
