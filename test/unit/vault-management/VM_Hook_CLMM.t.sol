// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {ModuleTest} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";
import {
    VM_Hook_CLMM_Exposed
} from "@mocks/vault-management/VM_Hook_CLMM_Exposed.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {B_PaymentClientMock} from "@mocks/base/B_PaymentClientMock.sol";
import {
    PR_SlugCoverageManagerMock
} from "@mocks/payments-and-rewards/PR_SlugCoverageManagerMock.sol";
import {
    PR_GraduationRangeManagerMock
} from "@mocks/payments-and-rewards/PR_GraduationRangeManagerMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {
    ModifyLiquidityParams,
    SwapParams
} from "v4-core/types/PoolOperation.sol";
import {BalanceDelta, toBalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {
    BeforeSwapDelta,
    BeforeSwapDeltaLibrary
} from "v4-core/types/BeforeSwapDelta.sol";

/* Test VM_Hook_CLMM
    ├── Given supportsInterface(interfaceId) is called
    │   ├── And interfaceId is VM_IVaultManager
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   ├── And interfaceId is VM_IHook_Base
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   └── And interfaceId is B_IDependencyReceiver
    │       └── When the function is called
    │           └── Then it should return true
    ├── Given init(orchestrator_, metadata, configData) is called
    │   ├── When the function is called with valid config
    │   │   └── Then it should set token, poolManager, configs
    │   └── When init() is called again
    │       └── Then it should revert InvalidInitialization
    ├── Given setAuthorizedLiquidityManager(manager_) is called
    │   ├── And authorizedLiquidityManager is already set
    │   │   └── When the function is called
    │   │       └── Then it should revert AuthorizedLiquidityManagerAlreadySet
    │   └── And authorizedLiquidityManager is not set
    │       └── When the function is called
    │           └── Then it should set authorizedLiquidityManager
    ├── Given transferOrchestratorToken(to_, amount_) is called
    │   ├── And the caller is not a payment client
    │   │   └── When the function is called
    │   │       └── Then it should revert Module__OnlyCallableByPaymentClient
    │   └── And the caller is a payment client and to_ is valid
    │       └── When the function is called
    │           └── Then it should transfer tokens to to_
    ├── Given beforeInitialize(sender, key, sqrtPriceX96) is called (via permittedCaller)
    │   ├── And pool key currencies do not match tokenConfig
    │   │   └── When the function is called
    │   │       └── Then it should revert InvalidPoolCurrencies
    │   ├── And tickSpacing is not a divisor of slugRangeWidth
    │   │   └── When the function is called
    │   │       └── Then it should revert InvalidTickSpacing
    │   ├── And sqrtPriceX96 does not match startingTick
    │   │   └── When the function is called
    │   │       └── Then it should revert InvalidInitialPrice
    │   └── And all validations pass
    │       └── When the function is called
    │           └── Then it should store poolKey and return selector
    └── Given view getters (token, getState, getTokenConfig, getPoolKey, treasury, hasGraduated) are called
        └── When the function is called
            └── Then it should return the set values
*/
contract VM_Hook_CLMM_Test is ModuleTest {
    VM_Hook_CLMM sut;

    B_PaymentClientMock paymentClient;
    PR_SlugCoverageManagerMock slugCoverageManagerMock;
    PR_GraduationRangeManagerMock graduationRangeManagerMock;
    ERC20Mock collateralToken;

    int24 constant STARTING_TICK = 0;
    uint24 constant GAMMA = 600;
    uint24 constant SLUG_RANGE_WIDTH = 120;
    int24 constant TICK_SPACING = 60;

    function setUp() public {
        collateralToken = new ERC20Mock("Collateral", "COL", 18);
        slugCoverageManagerMock = new PR_SlugCoverageManagerMock();
        graduationRangeManagerMock = new PR_GraduationRangeManagerMock();

        address impl = address(new VM_Hook_CLMM());
        sut = VM_Hook_CLMM(Clones.clone(impl));

        _setUpOrchestrator(sut);

        bytes memory configData = _configData();
        sut.init(_orchestrator, _METADATA, configData);

        address[] memory deps = new address[](2);
        deps[0] = address(slugCoverageManagerMock);
        deps[1] = address(graduationRangeManagerMock);
        sut.supplyDependencies(deps);

        sut.initPermittedCaller(address(this));

        paymentClient = new B_PaymentClientMock();
        _addLogicModuleToOrchestrator(address(paymentClient));
    }

    function _configData() internal view returns (bytes memory) {
        VM_IHook_CLMM.TickGeometryConfig memory tickGeometryConfig =
            VM_IHook_CLMM.TickGeometryConfig({
                startingTick: STARTING_TICK, gamma: GAMMA
            });
        VM_IHook_CLMM.FeeConfig memory feeConfig =
            VM_IHook_CLMM.FeeConfig({protocolFeeBps: 0, treasury: treasury});
        bool curveIsToken0 = address(_token) < address(collateralToken);
        VM_IHook_CLMM.TokenConfig memory tokenConfig = VM_IHook_CLMM.TokenConfig({
            isToken0: curveIsToken0,
            collateralToken: address(collateralToken),
            curveToken: address(_token)
        });
        return abi.encode(
            address(_token),
            IPoolManager(address(0)),
            tickGeometryConfig,
            feeConfig,
            tokenConfig
        );
    }

    function _poolKeyValid() internal view returns (PoolKey memory) {
        address c0 = address(_token) < address(collateralToken)
            ? address(_token)
            : address(collateralToken);
        address c1 = address(_token) < address(collateralToken)
            ? address(collateralToken)
            : address(_token);
        return PoolKey({
            currency0: Currency.wrap(c0),
            currency1: Currency.wrap(c1),
            fee: 3000,
            tickSpacing: TICK_SPACING,
            hooks: IHooks(address(0))
        });
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(address(sut.orchestrator()), address(_orchestrator));
        assertEq(address(sut.token()), address(_token));
        assertEq(address(sut.poolManager()), address(0));
        assertEq(sut.slugCoverageManager().rebalancingConfig().maxSupply, 1e27);
        assertEq(
            PR_IGraduationRangeManager(sut.graduationRangeManager()).graduationConfig().targetTokenSells,
            8e26
        );
        assertEq(sut.treasury(), treasury);
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        sut.init(_orchestrator, _METADATA, _configData());
    }

    //--------------------------------------------------------------------------
    // Tests: supportsInterface

    function testPublicSupportsInterface_returnsTrueGivenVM_IVaultManager()
        public
        view
    {
        assertTrue(sut.supportsInterface(type(VM_IVaultManager).interfaceId));
    }

    function testPublicSupportsInterface_returnsTrueGivenVM_IHook_Base()
        public
        view
    {
        assertTrue(sut.supportsInterface(type(VM_IHook_Base).interfaceId));
    }

    function testPublicSupportsInterface_returnsTrueGivenB_IDependencyReceiver()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(type(B_IDependencyReceiver).interfaceId)
        );
    }

    //--------------------------------------------------------------------------
    // Tests: setAuthorizedLiquidityManager

    function testExternalSetAuthorizedLiquidityManager_succeedsGivenNotYetSet()
        public
    {
        address manager = makeAddr("manager");
        sut.setAuthorizedLiquidityManager(manager);
        assertEq(sut.authorizedLiquidityManager(), manager);
    }

    function testExternalSetAuthorizedLiquidityManager_revertsGivenAlreadySet()
        public
    {
        sut.setAuthorizedLiquidityManager(makeAddr("manager"));
        vm.expectRevert(
            VM_IHook_CLMM.AuthorizedLiquidityManagerAlreadySet.selector
        );
        sut.setAuthorizedLiquidityManager(makeAddr("other"));
    }

    //--------------------------------------------------------------------------
    // Tests: transferOrchestratorToken

    function testExternalTransferOrchestratorToken_revertsGivenCallerNotPaymentClient()
        public
    {
        _token.mint(address(sut), 100e18);
        vm.prank(makeAddr("random"));
        vm.expectRevert(CP_IModule.Module__OnlyCallableByPaymentClient.selector);
        sut.transferOrchestratorToken(makeAddr("to"), 100e18);
    }

    function testExternalTransferOrchestratorToken_succeedsGivenPaymentClientAndValidTo()
        public
    {
        _token.mint(address(sut), 100e18);
        address to = makeAddr("to");
        vm.prank(address(paymentClient));
        vm.expectEmit(true, true, true, true);
        emit VM_IVaultManager.TransferOrchestratorToken(to, 100e18);
        sut.transferOrchestratorToken(to, 100e18);
        assertEq(_token.balanceOf(to), 100e18);
        assertEq(_token.balanceOf(address(sut)), 0);
    }

    function testExternalTransferOrchestratorToken_revertsGivenToZero() public {
        vm.prank(address(paymentClient));
        vm.expectRevert(CP_IModule.Module__InvalidAddress.selector);
        sut.transferOrchestratorToken(address(0), 0);
    }

    //--------------------------------------------------------------------------
    // Tests: beforeInitialize (via permittedCaller)

    function testExternalBeforeInitialize_revertsGivenInvalidPoolCurrencies()
        public
    {
        PoolKey memory key = _poolKeyValid();
        key.currency0 = Currency.wrap(address(1));
        key.currency1 = Currency.wrap(address(2));
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        vm.expectRevert(VM_IHook_CLMM.InvalidPoolCurrencies.selector);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);
    }

    function testExternalBeforeInitialize_revertsGivenInvalidTickSpacing()
        public
    {
        PoolKey memory key = _poolKeyValid();
        key.tickSpacing = 7;
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        vm.expectRevert(VM_IHook_CLMM.InvalidTickSpacing.selector);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);
    }

    function testExternalBeforeInitialize_revertsGivenInvalidInitialPrice()
        public
    {
        PoolKey memory key = _poolKeyValid();
        uint160 wrongSqrtPriceX96 = TickMath.getSqrtPriceAtTick(100);
        vm.expectRevert(VM_IHook_CLMM.InvalidInitialPrice.selector);
        sut.beforeInitialize(address(this), key, wrongSqrtPriceX96);
    }

    function testExternalBeforeInitialize_succeedsGivenValidParams() public {
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        bytes4 selector = sut.beforeInitialize(address(this), key, sqrtPriceX96);
        assertEq(selector, sut.beforeInitialize.selector);
        PoolKey memory storedKey = sut.getPoolKey();
        assertEq(
            Currency.unwrap(storedKey.currency0), Currency.unwrap(key.currency0)
        );
        assertEq(
            Currency.unwrap(storedKey.currency1), Currency.unwrap(key.currency1)
        );
    }

    //--------------------------------------------------------------------------
    // Tests: View getters

    function testPublicGetState_returnsInitialState() public view {
        VM_IHook_CLMM.BondingCurveState memory state = sut.getState();
        assertEq(state.totalTokensSold, 0);
        assertEq(state.totalProceeds, 0);
    }

    function testPublicGetTokenConfig_returnsConfigFromInit() public view {
        VM_IHook_CLMM.TokenConfig memory tc = sut.getTokenConfig();
        assertEq(tc.curveToken, address(_token));
        assertEq(tc.collateralToken, address(collateralToken));
    }

    function testPublicSupplyConfigFromModules_maxSupplyFromCoverageManager_targetTokenSellsFromGraduationManager()
        public
        view
    {
        assertEq(sut.slugCoverageManager().rebalancingConfig().maxSupply, 1e27);
        assertEq(
            PR_IGraduationRangeManager(sut.graduationRangeManager()).graduationConfig().targetTokenSells,
            8e26
        );
    }

    function testPublicHasGraduated_returnsFalseInitially() public view {
        assertFalse(sut.hasGraduated());
    }

    function testPublicToken_returnsCurveToken() public view {
        assertEq(address(sut.token()), address(_token));
    }

    function testPublicGetDependencyInterfaceIds_returnsSlugCoverageAndGraduationRangeManagerIds()
        public
        view
    {
        bytes4[] memory ids = sut.getDependencyInterfaceIds();
        assertEq(ids.length, 2);
        assertEq(ids[0], type(PR_ISlugCoverageManager).interfaceId);
        assertEq(ids[1], type(PR_IGraduationRangeManager).interfaceId);
    }

    //--------------------------------------------------------------------------
    // Tests: beforeAddLiquidity / beforeRemoveLiquidity (onlyAuthorizedLiquidityManagerDuringCurvePhase)

    function testExternalBeforeAddLiquidity_revertsGivenUnauthorizedSender()
        public
    {
        address authorized = makeAddr("authorized");
        address unauthorized = makeAddr("unauthorized");
        sut.setAuthorizedLiquidityManager(authorized);

        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        ModifyLiquidityParams memory params;
        vm.expectRevert(
            VM_IHook_CLMM.LiquidityRestrictedDuringCurvePhase.selector
        );
        sut.beforeAddLiquidity(unauthorized, key, params, "");
    }

    function testExternalBeforeRemoveLiquidity_revertsGivenUnauthorizedSender()
        public
    {
        address authorized = makeAddr("authorized");
        address unauthorized = makeAddr("unauthorized");
        sut.setAuthorizedLiquidityManager(authorized);

        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        ModifyLiquidityParams memory params;
        vm.expectRevert(
            VM_IHook_CLMM.LiquidityRestrictedDuringCurvePhase.selector
        );
        sut.beforeRemoveLiquidity(unauthorized, key, params, "");
    }

    /// @dev Covers _beforeAddLiquidity return (line 454). Call as permittedCaller (this), sender = authorized.
    function testExternalBeforeAddLiquidity_returnsSelectorGivenAuthorizedSender()
        public
    {
        address authorized = makeAddr("authorized");
        sut.setAuthorizedLiquidityManager(authorized);

        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        ModifyLiquidityParams memory params;
        bytes4 selector = sut.beforeAddLiquidity(authorized, key, params, "");
        assertEq(selector, sut.beforeAddLiquidity.selector);
    }

    /// @dev Covers _beforeRemoveLiquidity return (line 468). Call as permittedCaller (this), sender = authorized.
    function testExternalBeforeRemoveLiquidity_returnsSelectorGivenAuthorizedSender()
        public
    {
        address authorized = makeAddr("authorized");
        sut.setAuthorizedLiquidityManager(authorized);

        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        ModifyLiquidityParams memory params;
        bytes4 selector = sut.beforeRemoveLiquidity(authorized, key, params, "");
        assertEq(selector, sut.beforeRemoveLiquidity.selector);
    }

    //--------------------------------------------------------------------------
    // Tests: beforeSwap (fee path)

    function testExternalBeforeSwap_returnsFeeDeltaGivenBuyAndFeeConfig()
        public
    {
        VM_Hook_CLMM sutWithFees =
            _createHookWithFeeConfig(200, makeAddr("treasury"));
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sutWithFees.beforeInitialize(address(this), key, sqrtPriceX96);

        bool curveIsToken0 = address(_token) < address(collateralToken);
        SwapParams memory params = SwapParams({
            amountSpecified: -1e18,
            sqrtPriceLimitX96: 0,
            zeroForOne: !curveIsToken0
        });

        (bytes4 selector, BeforeSwapDelta delta, uint24 feeOverride) =
            sutWithFees.beforeSwap(address(this), key, params, "");
        assertEq(selector, sutWithFees.beforeSwap.selector);
        assertGt(BeforeSwapDeltaLibrary.getSpecifiedDelta(delta), 0);
        assertEq(feeOverride, 0);
    }

    /// @dev Covers _beforeSwap branch inputAmount > maxSafeInput (386-388): input is capped to avoid overflow; after cap feeAmount >= 1e24 so hook returns 0 delta
    function testExternalBeforeSwap_capsInputAmountWhenAboveMaxSafeInput()
        public
    {
        uint24 protocolFeeBps = 200;
        VM_Hook_CLMM sutWithFees =
            _createHookWithFeeConfig(protocolFeeBps, makeAddr("treasury"));
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sutWithFees.beforeInitialize(address(this), key, sqrtPriceX96);

        uint maxSafeInput =
            uint(int(type(int128).max)) * 10_000 / uint(protocolFeeBps);
        int hugeInput = -int(maxSafeInput + 1);
        bool curveIsToken0 = address(_token) < address(collateralToken);
        SwapParams memory params = SwapParams({
            amountSpecified: hugeInput,
            sqrtPriceLimitX96: 0,
            zeroForOne: !curveIsToken0
        });

        (bytes4 selector, BeforeSwapDelta delta, uint24 feeOverride) =
            sutWithFees.beforeSwap(address(this), key, params, "");
        assertEq(selector, sutWithFees.beforeSwap.selector);
        // Capped fee = maxSafeInput * protocolFeeBps / 10000 = type(int128).max >= 1e24, so fee path returns 0 (skip large fees)
        assertEq(BeforeSwapDeltaLibrary.getSpecifiedDelta(delta), 0);
        assertEq(feeOverride, 0);
    }

    function _createHookWithFeeConfig(uint24 protocolFeeBps, address treasury_)
        internal
        returns (VM_Hook_CLMM sutWithFees)
    {
        VM_IHook_CLMM.TickGeometryConfig memory tickGeometryConfig =
            VM_IHook_CLMM.TickGeometryConfig({
                startingTick: STARTING_TICK, gamma: GAMMA
            });
        VM_IHook_CLMM.FeeConfig memory feeConfig = VM_IHook_CLMM.FeeConfig({
            protocolFeeBps: protocolFeeBps, treasury: treasury_
        });
        bool curveIsToken0 = address(_token) < address(collateralToken);
        VM_IHook_CLMM.TokenConfig memory tokenConfig = VM_IHook_CLMM.TokenConfig({
            isToken0: curveIsToken0,
            collateralToken: address(collateralToken),
            curveToken: address(_token)
        });
        bytes memory configData = abi.encode(
            address(_token),
            IPoolManager(address(0)),
            tickGeometryConfig,
            feeConfig,
            tokenConfig
        );

        address impl = address(new VM_Hook_CLMM());
        sutWithFees = VM_Hook_CLMM(Clones.clone(impl));
        _setUpOrchestrator(sutWithFees);
        sutWithFees.init(_orchestrator, _METADATA, configData);
        address[] memory deps = new address[](2);
        deps[0] = address(slugCoverageManagerMock);
        deps[1] = address(graduationRangeManagerMock);
        sutWithFees.supplyDependencies(deps);
        sutWithFees.initPermittedCaller(address(this));
        return sutWithFees;
    }

    //--------------------------------------------------------------------------
    // Tests: afterSwap (_handlePurchase, _handleSale, _checkAndHandleGraduation)

    function testExternalAfterSwap_updatesStateAndEmitsTokensPurchasedGivenPurchaseDelta()
        public
    {
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        uint tokensBought = 1e18;
        uint collateralPaid = 2e18;
        bool curveIsToken0 = sut.getTokenConfig().isToken0;
        BalanceDelta delta = curveIsToken0
            ? toBalanceDelta(
                int128(int(tokensBought)), -int128(int(collateralPaid))
            )
            : toBalanceDelta(
                -int128(int(collateralPaid)), int128(int(tokensBought))
            );

        SwapParams memory swapParams;
        bytes memory hookData = abi.encode(tokensBought);

        vm.expectEmit(true, true, true, true);
        emit VM_IHook_CLMM.TokensPurchased(
            address(this),
            tokensBought,
            collateralPaid,
            collateralPaid * 1e18 / tokensBought
        );

        sut.afterSwap(address(this), key, swapParams, delta, hookData);

        VM_IHook_CLMM.BondingCurveState memory state = sut.getState();
        assertEq(state.totalTokensSold, tokensBought);
        assertEq(state.totalProceeds, collateralPaid);
    }

    /// @dev Covers _handlePurchase hookData_.length >= 32 slippage revert (494-495)
    function testExternalAfterSwap_revertsInsufficientTokensOutGivenPurchaseSlippageExceeded()
        public
    {
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        uint tokensBought = 1e18;
        uint minTokensOut = 2e18; // higher than actual
        uint collateralPaid = 2e18;
        bool curveIsToken0 = sut.getTokenConfig().isToken0;
        BalanceDelta delta = curveIsToken0
            ? toBalanceDelta(
                int128(int(tokensBought)), -int128(int(collateralPaid))
            )
            : toBalanceDelta(
                -int128(int(collateralPaid)), int128(int(tokensBought))
            );
        bytes memory hookData = abi.encode(minTokensOut);

        vm.expectRevert(
            abi.encodeWithSelector(
                VM_IHook_CLMM.InsufficientTokensOut.selector,
                tokensBought,
                minTokensOut
            )
        );
        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0, sqrtPriceLimitX96: 0, zeroForOne: false
            }),
            delta,
            hookData
        );
    }

    function testExternalAfterSwap_updatesStateAndEmitsTokensSoldGivenSaleDelta()
        public
    {
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        uint tokensBought = 1e18;
        uint collateralPaid = 2e18;
        bool curveIsToken0 = sut.getTokenConfig().isToken0;
        BalanceDelta purchaseDelta = curveIsToken0
            ? toBalanceDelta(
                int128(int(tokensBought)), -int128(int(collateralPaid))
            )
            : toBalanceDelta(
                -int128(int(collateralPaid)), int128(int(tokensBought))
            );
        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0, sqrtPriceLimitX96: 0, zeroForOne: false
            }),
            purchaseDelta,
            abi.encode(tokensBought)
        );

        uint tokensSold = 1e18;
        uint collateralReceived = 2e18;
        BalanceDelta saleDelta = curveIsToken0
            ? toBalanceDelta(
                -int128(int(tokensSold)), int128(int(collateralReceived))
            )
            : toBalanceDelta(
                int128(int(collateralReceived)), -int128(int(tokensSold))
            );

        bool zeroForOneSale = curveIsToken0;
        uint expectedPrice = collateralReceived * 1e18 / tokensSold;
        vm.expectEmit(true, true, false, true);
        emit VM_IHook_CLMM.TokensSold(
            address(this), tokensSold, collateralReceived, expectedPrice
        );

        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0,
                sqrtPriceLimitX96: 0,
                zeroForOne: zeroForOneSale
            }),
            saleDelta,
            abi.encode(collateralReceived)
        );

        VM_IHook_CLMM.BondingCurveState memory state = sut.getState();
        assertEq(state.totalTokensSold, 0);
    }

    /// @dev Covers _handleSale slippage revert: hookData minCollateralOut > collateralReceived
    function testExternalAfterSwap_revertsInsufficientCollateralOutGivenSaleSlippageExceeded()
        public
    {
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        uint tokensBought = 1e18;
        uint collateralPaid = 2e18;
        bool curveIsToken0 = sut.getTokenConfig().isToken0;
        BalanceDelta purchaseDelta = curveIsToken0
            ? toBalanceDelta(
                int128(int(tokensBought)), -int128(int(collateralPaid))
            )
            : toBalanceDelta(
                -int128(int(collateralPaid)), int128(int(tokensBought))
            );
        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0, sqrtPriceLimitX96: 0, zeroForOne: false
            }),
            purchaseDelta,
            abi.encode(tokensBought)
        );

        uint tokensSold = 1e18;
        uint collateralReceived = 1e18;
        BalanceDelta saleDelta = curveIsToken0
            ? toBalanceDelta(
                -int128(int(tokensSold)), int128(int(collateralReceived))
            )
            : toBalanceDelta(
                int128(int(collateralReceived)), -int128(int(tokensSold))
            );
        uint minCollateralOut = 2e18;
        bytes memory hookData = abi.encode(minCollateralOut);

        vm.expectRevert(
            abi.encodeWithSelector(
                VM_IHook_CLMM.InsufficientCollateralOut.selector,
                collateralReceived,
                minCollateralOut
            )
        );
        bool zeroForOneSale = curveIsToken0;
        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0,
                sqrtPriceLimitX96: 0,
                zeroForOne: zeroForOneSale
            }),
            saleDelta,
            hookData
        );
    }

    /// @dev Covers _handleSale else branch state.totalTokensSold = 0 (552-555) when state.totalTokensSold < tokensSold
    function testExternalAfterSwap_setsTotalTokensSoldToZeroGivenSaleExceedsState()
        public
    {
        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        // No prior purchase: state.totalTokensSold is 0. Simulate a sale (e.g. from a mismatched accounting edge case).
        uint tokensSold = 1e18;
        uint collateralReceived = 1e18;
        bool curveIsToken0 = sut.getTokenConfig().isToken0;
        BalanceDelta saleDelta = curveIsToken0
            ? toBalanceDelta(
                -int128(int(tokensSold)), int128(int(collateralReceived))
            )
            : toBalanceDelta(
                int128(int(collateralReceived)), -int128(int(tokensSold))
            );
        bool zeroForOneSale = curveIsToken0;

        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0,
                sqrtPriceLimitX96: 0,
                zeroForOne: zeroForOneSale
            }),
            saleDelta,
            "" // no slippage check
        );

        VM_IHook_CLMM.BondingCurveState memory state = sut.getState();
        assertEq(state.totalTokensSold, 0);
    }

    function testExternalAfterSwap_setsGraduatedAndEmitsTokenGraduatedGivenGraduationManagerReturnsGraduated()
        public
    {
        graduationRangeManagerMock.setGraduationResult(true, 100e18, 50e18);

        PoolKey memory key = _poolKeyValid();
        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(STARTING_TICK);
        sut.beforeInitialize(address(this), key, sqrtPriceX96);

        vm.expectEmit(true, true, true, true);
        emit VM_IHook_CLMM.TokenGraduated(0, 100e18, 50e18);

        sut.afterSwap(
            address(this),
            key,
            SwapParams({
                amountSpecified: 0, sqrtPriceLimitX96: 0, zeroForOne: false
            }),
            toBalanceDelta(0, 0),
            ""
        );

        assertTrue(sut.hasGraduated());
    }

    //--------------------------------------------------------------------------
    // Tests: seedInitialSlugs

    function testExternalSeedInitialSlugs_succeedsGivenTokenBalanceAndAuthorizedManager()
        public
    {
        sut.setAuthorizedLiquidityManager(address(this));
        _token.mint(address(sut), 20e18);
        sut.seedInitialSlugs();
    }

    //--------------------------------------------------------------------------
    // Tests: _requireAuthorizedLiquidityManagerDuringCurvePhase (exposed)

    function testInternalRequireAuthorizedLiquidityManagerDuringCurvePhase_revertsGivenCurvePhaseAndSenderNotAllowed()
        public
    {
        VM_Hook_CLMM_Exposed exposed = _deployExposedHook();
        vm.expectRevert(
            VM_IHook_CLMM.LiquidityRestrictedDuringCurvePhase.selector
        );
        exposed.exposed_requireAuthorizedLiquidityManagerDuringCurvePhase(
            makeAddr("random")
        );
    }

    function testInternalRequireAuthorizedLiquidityManagerDuringCurvePhase_succeedsGivenCurvePhaseAndSenderIsAuthorized()
        public
    {
        VM_Hook_CLMM_Exposed exposed = _deployExposedHook();
        address manager = makeAddr("manager");
        exposed.setAuthorizedLiquidityManager(manager);
        exposed.exposed_requireAuthorizedLiquidityManagerDuringCurvePhase(
            manager
        );
    }

    function testInternalRequireAuthorizedLiquidityManagerDuringCurvePhase_succeedsGivenCurvePhaseAndSenderIsSelf()
        public
    {
        VM_Hook_CLMM_Exposed exposed = _deployExposedHook();
        exposed.exposed_requireAuthorizedLiquidityManagerDuringCurvePhase(
            address(exposed)
        );
    }

    function _deployExposedHook()
        internal
        returns (VM_Hook_CLMM_Exposed exposed)
    {
        exposed = VM_Hook_CLMM_Exposed(
            Clones.clone(address(new VM_Hook_CLMM_Exposed()))
        );
        _setUpOrchestrator(exposed);
        exposed.init(_orchestrator, _METADATA, _configData());
        address[] memory deps = new address[](2);
        deps[0] = address(slugCoverageManagerMock);
        deps[1] = address(graduationRangeManagerMock);
        exposed.supplyDependencies(deps);
        exposed.initPermittedCaller(address(this));
    }
}
