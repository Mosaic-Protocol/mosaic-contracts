// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {ModuleTest} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";

import {
    PR_IV4LiquidityOperator
} from "@pr/interfaces/PR_IV4LiquidityOperator.sol";
import {PR_V4LiquidityOperator} from "@pr/PR_V4LiquidityOperator.sol";
import {
    PR_V4LiquidityOperator_Exposed
} from "@mocks/payments-and-rewards/PR_V4LiquidityOperator_Exposed.sol";
import {
    PR_PositionManagerMock
} from "@mocks/payments-and-rewards/PR_PositionManagerMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {
    IAllowanceTransfer
} from "permit2/src/interfaces/IAllowanceTransfer.sol";

/* Test PR_V4LiquidityOperator
    ├── Given supportsInterface(interfaceId) is called
    │   ├── And interfaceId is PR_IV4LiquidityOperator
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   └── And interfaceId is unknown
    │       └── When the function is called
    │           └── Then it should return false
    ├── Given init(orchestrator_, metadata, configData_) is called
    │   ├── And configData_ decodes to address(0) for PositionManager
    │   │   └── When the function is called
    │   │       └── Then it should revert PositionManagerNotSet
    │   ├── When the function is called with valid orchestrator and PositionManager
    │   │   └── Then it should set orchestrator and positionManager
    │   └── When init() is called again
    │       └── Then it should revert InvalidInitialization
    ├── Given mintPosition(...) is called
    │   ├── And the caller is not an active module
    │   │   └── When the function is called
    │   │       └── Then it should revert NotActiveModule
    │   └── And the caller is an active module
    │       └── When the function is called
    │           └── Then it should emit PositionMinted and return tokenId
    ├── Given renewApprovals(poolKey_) is called
    │   ├── And the caller is not an active module
    │   │   └── When the function is called
    │   │       └── Then it should revert NotActiveModule
    │   └── And the caller is an active module (success path requires Permit2; see e2e)
    ├── Given executePositionManagerActions(actions_, params_, useWithoutUnlock_) is called
    │   ├── And useWithoutUnlock_ is true
    │   │   └── When the PositionManager succeeds
    │   │       └── Then it should return true
    │   ├── And useWithoutUnlock_ is false
    │   │   └── When the PositionManager succeeds
    │   │       └── Then it should return true
    │   └── And useWithoutUnlock_ is false and PositionManager reverts AlreadyUnlocked
    │       └── When the function is called
    │           └── Then it should fallback to modifyLiquiditiesWithoutUnlock and return true
    └── Given positionManager() is called
        └── When the function is called
            └── Then it should return the set PositionManager address
*/
contract PR_V4LiquidityOperator_Test is ModuleTest {
    PR_V4LiquidityOperator sut;

    PR_PositionManagerMock positionManagerMock;
    ERC20Mock token0;
    ERC20Mock token1;

    function setUp() public {
        positionManagerMock = new PR_PositionManagerMock();
        positionManagerMock.setNextTokenId(1);

        token0 = new ERC20Mock("Token0", "TK0", 18);
        token1 = new ERC20Mock("Token1", "TK1", 18);

        address impl = address(new PR_V4LiquidityOperator());
        sut = PR_V4LiquidityOperator(Clones.clone(impl));

        _setUpOrchestrator(sut);

        bytes memory configData =
            abi.encode(IPositionManager(address(positionManagerMock)));
        sut.init(_orchestrator, _METADATA, configData);
    }

    function _poolKey() internal view returns (PoolKey memory) {
        return PoolKey({
            currency0: Currency.wrap(address(token0)),
            currency1: Currency.wrap(address(token1)),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(0))
        });
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(address(sut.orchestrator()), address(_orchestrator));
        assertEq(address(sut.positionManager()), address(positionManagerMock));
    }

    function testInit_revertsGivenPositionManagerZero() public {
        address impl = address(new PR_V4LiquidityOperator());
        PR_V4LiquidityOperator operator =
            PR_V4LiquidityOperator(Clones.clone(impl));
        _setUpOrchestrator(operator);

        bytes memory configData = abi.encode(IPositionManager(address(0)));
        vm.expectRevert(PR_IV4LiquidityOperator.PositionManagerNotSet.selector);
        operator.init(_orchestrator, _METADATA, configData);
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        bytes memory configData =
            abi.encode(IPositionManager(address(positionManagerMock)));
        sut.init(_orchestrator, _METADATA, configData);
    }

    //--------------------------------------------------------------------------
    // Tests: supportsInterface

    function testPublicSupportsInterface_returnsTrueGivenPR_IV4LiquidityOperator()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(type(PR_IV4LiquidityOperator).interfaceId)
        );
    }

    function testPublicSupportsInterface_returnsFalseGivenUnknownInterface()
        public
        view
    {
        assertFalse(sut.supportsInterface(0xffffffff));
    }

    //--------------------------------------------------------------------------
    // Tests: positionManager

    function testPublicPositionManager_returnsSetAddress() public view {
        assertEq(address(sut.positionManager()), address(positionManagerMock));
    }

    //--------------------------------------------------------------------------
    // Tests: mintPosition

    function testExternalMintPosition_revertsGivenCallerNotModule() public {
        _orchestrator.addModuleForTesting(address(this));
        vm.prank(makeAddr("random"));
        vm.expectRevert(
            abi.encodeWithSelector(
                PR_IV4LiquidityOperator.NotActiveModule.selector,
                makeAddr("random")
            )
        );
        sut.mintPosition(
            _poolKey(), -60, 60, 1000, 1e18, 1e18, address(this), false
        );
    }

    function testExternalMintPosition_emitsPositionMintedAndReturnsTokenId()
        public
    {
        _orchestrator.addModuleForTesting(address(this));

        vm.expectEmit(true, true, true, true);
        emit PR_IV4LiquidityOperator.PositionMinted(1, -60, 60, 1000);

        uint tokenId = sut.mintPosition(
            _poolKey(), -60, 60, 1000, 1e18, 1e18, address(this), false
        );

        assertEq(tokenId, 1);
    }

    function testExternalMintPosition_returnsNextTokenIdGivenUseWithoutUnlockTrue()
        public
    {
        _orchestrator.addModuleForTesting(address(this));

        uint tokenId = sut.mintPosition(
            _poolKey(), -60, 60, 1000, 1e18, 1e18, address(this), true
        );

        assertEq(tokenId, 1);
    }

    //--------------------------------------------------------------------------
    // Tests: renewApprovals

    function testExternalRenewApprovals_revertsGivenCallerNotModule() public {
        _orchestrator.addModuleForTesting(address(this));
        vm.prank(makeAddr("random"));
        vm.expectRevert(
            abi.encodeWithSelector(
                PR_IV4LiquidityOperator.NotActiveModule.selector,
                makeAddr("random")
            )
        );
        sut.renewApprovals(_poolKey());
    }

    /// @dev Covers renewApprovals success path (lines 175-189): token approvals and PERMIT2.approve
    function testExternalRenewApprovals_succeedsGivenModuleAndPermit2Mocked()
        public
    {
        _orchestrator.addModuleForTesting(address(this));

        address permit2 = address(0x000000000022D473030F116dDEE9F6B43aC78BA3);
        vm.mockCall(
            permit2,
            abi.encodeWithSelector(IAllowanceTransfer.approve.selector),
            ""
        );

        sut.renewApprovals(_poolKey());

        assertEq(token0.allowance(address(sut), permit2), type(uint).max);
        assertEq(token1.allowance(address(sut), permit2), type(uint).max);
    }

    //--------------------------------------------------------------------------
    // Tests: executePositionManagerActions

    function testPublicExecutePositionManagerActions_returnsTrueGivenUseWithoutUnlockTrue()
        public
    {
        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        bool success = sut.executePositionManagerActions(actions, params, true);
        assertTrue(success);
    }

    function testPublicExecutePositionManagerActions_returnsTrueGivenUseWithoutUnlockFalse()
        public
    {
        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        bool success = sut.executePositionManagerActions(actions, params, false);
        assertTrue(success);
    }

    function testPublicExecutePositionManagerActions_returnsTrueGivenModifyLiquiditiesRevertsAlreadyUnlocked()
        public
    {
        positionManagerMock.setRevertModifyLiquiditiesWithAlreadyUnlocked(true);

        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        bool success = sut.executePositionManagerActions(actions, params, false);
        assertTrue(success);
    }

    function testPublicExecutePositionManagerActions_returnsTrueGivenModifyLiquiditiesWithoutUnlockRevertsAndModifyLiquiditiesSucceeds()
        public
    {
        positionManagerMock.setRevertModifyLiquiditiesWithoutUnlock(true);

        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        bool success = sut.executePositionManagerActions(actions, params, true);
        assertTrue(success);
    }

    function testPublicExecutePositionManagerActions_revertsGivenModifyLiquiditiesRevertsWithManagerLocked()
        public
    {
        positionManagerMock.setRevertModifyLiquiditiesWithAlreadyUnlocked(false);
        positionManagerMock.setRevertModifyLiquiditiesWithManagerLocked(true);

        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        vm.expectRevert(IPoolManager.ManagerLocked.selector);
        sut.executePositionManagerActions(actions, params, false);
    }

    /// @dev Covers _isAlreadyUnlockedReason "length < 4" branch: short reason returns false, then _revertWithReason propagates
    function testPublicExecutePositionManagerActions_revertsWithCustomReasonGivenModifyLiquiditiesRevertsWithShortReason()
        public
    {
        bytes memory shortReason = hex"112233";
        positionManagerMock.setRevertModifyLiquiditiesWithCustomReason(
            shortReason
        );

        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        vm.expectRevert(shortReason);
        sut.executePositionManagerActions(actions, params, false);
    }

    /// @dev Covers _revertWithReason(reason_.length == 0): empty reason leads to PositionMintFailed revert
    function testPublicExecutePositionManagerActions_revertsPositionMintFailedGivenModifyLiquiditiesRevertsWithEmptyReason()
        public
    {
        positionManagerMock.setRevertModifyLiquiditiesWithEmptyReason(true);

        bytes memory actions = new bytes(1);
        bytes[] memory params = new bytes[](1);
        params[0] = "";
        vm.expectRevert(PR_IV4LiquidityOperator.PositionMintFailed.selector);
        sut.executePositionManagerActions(actions, params, false);
    }

    //--------------------------------------------------------------------------
    // Tests: _isManagerLockedReason / _isInsufficientBalanceError (exposed)

    function testInternalIsManagerLockedReason_returnsTrueGivenManagerLockedSelector()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory reason =
            abi.encodeWithSelector(IPoolManager.ManagerLocked.selector);
        assertTrue(exposed.exposed_isManagerLockedReason(reason));
    }

    function testInternalIsManagerLockedReason_returnsFalseGivenShortReason()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory shortReason = hex"112233";
        assertFalse(exposed.exposed_isManagerLockedReason(shortReason));
    }

    function testInternalIsManagerLockedReason_returnsFalseGivenOtherSelector()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory reason =
            abi.encodeWithSelector(IPoolManager.AlreadyUnlocked.selector);
        assertFalse(exposed.exposed_isManagerLockedReason(reason));
    }

    function testInternalIsInsufficientBalanceError_returnsTrueGivenERC20InsufficientBalanceSelector()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory reason = abi.encodePacked(bytes4(0xe450d38c));
        assertTrue(exposed.exposed_isInsufficientBalanceError(reason));
    }

    function testInternalIsInsufficientBalanceError_returnsTrueGivenWrappedErrorSelector()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory reason = abi.encodePacked(bytes4(0xf27f64e4));
        assertTrue(exposed.exposed_isInsufficientBalanceError(reason));
    }

    function testInternalIsInsufficientBalanceError_returnsFalseGivenShortReason()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory shortReason = hex"112233";
        assertFalse(exposed.exposed_isInsufficientBalanceError(shortReason));
    }

    function testInternalIsInsufficientBalanceError_returnsFalseGivenOtherSelector()
        public
    {
        address impl = address(new PR_V4LiquidityOperator_Exposed());
        PR_V4LiquidityOperator_Exposed exposed =
            PR_V4LiquidityOperator_Exposed(Clones.clone(impl));
        bytes memory reason =
            abi.encodeWithSelector(IPoolManager.ManagerLocked.selector);
        assertFalse(exposed.exposed_isInsufficientBalanceError(reason));
    }
}
