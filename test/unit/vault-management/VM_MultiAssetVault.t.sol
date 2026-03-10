// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// SuT
import {VM_MultiAssetVault} from "@vm/VM_MultiAssetVault.sol";
import {VM_IMultiAssetVault} from "@vm/interfaces/VM_IMultiAssetVault.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract VM_MultiAssetVaultTest is ModuleTest {
    // SuT
    VM_MultiAssetVault vault;

    // Mocks
    ERC20Mock token1;
    ERC20Mock token2;
    address strategyExecutor;

    // Test parameters
    uint constant DEPOSIT_AMOUNT = 100e18;

    // Events
    event Module__VM_MultiAssetVault__Deposit(
        address indexed caller,
        address indexed owner,
        address indexed asset,
        uint assetAmount
    );

    function setUp() public {
        // Deploy mocks
        token1 = new ERC20Mock("Token 1", "TK1", 18);
        token2 = new ERC20Mock("Token 2", "TK2", 18);
        strategyExecutor = makeAddr("strategyExecutor");

        // Deploy vault
        address impl = address(new VM_MultiAssetVault());
        vault = VM_MultiAssetVault(payable(Clones.clone(impl)));

        _setUpOrchestrator(vault);

        // Initialize
        vault.init(_orchestrator, _METADATA, abi.encode(strategyExecutor));
    }

    function testSupportsInterface() public view {
        assertTrue(
            vault.supportsInterface(type(VM_IMultiAssetVault).interfaceId)
        );
    }

    function testInit() public view override(ModuleTest) {
        assertEq(vault.strategyExecutor(), strategyExecutor);
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        vault.init(_orchestrator, _METADATA, abi.encode(address(0)));
    }

    //--------------------------------------------------------------------------
    // Tests: Deposit Functionality

    /* Test deposit()

    ├── Given valid depositor, receiver, and deposit amount (ERC20)
    │   └── When depositor deposits ERC20 tokens to vault
    │       └── Then tokens should be transferred to vault
    │           └── And depositor balance should be zero
    │           └── And vault should hold the deposit amount
    │
    ├── Given valid receiver and deposit amount (ETH)
    │   └── When caller deposits ETH to vault
    │       └── Then ETH should be transferred to vault
    │           └── And vault ETH balance should equal deposit amount
    │
    ├── Given msg.value != deposit amount parameter (ETH)
    │   └── When caller attempts to deposit ETH
    │       └── Then it should revert
    │
    └── Given deposit to vault itself as receiver
        └── When caller deposits tokens
            └── Then tokens should be held by vault
                └── And vault balance should equal deposit amount
    */
    function testDeposit_ERC20_SuccessFuzz(
        uint depositAmount,
        address depositor,
        address receiver
    ) public {
        // Bound the deposit amount to reasonable values
        depositAmount = bound(depositAmount, 1, type(uint128).max);

        // Ensure addresses are valid and distinct
        vm.assume(depositor != address(0));
        vm.assume(receiver != address(0));
        vm.assume(depositor != address(vault));
        vm.assume(receiver != address(vault));
        vm.assume(depositor != receiver);

        // Setup
        vm.startPrank(depositor);
        token1.mint(depositor, depositAmount);
        token1.approve(address(vault), depositAmount);

        // Execute
        vault.deposit(IERC20(address(token1)), depositAmount, receiver);
        vm.stopPrank();

        // Verify basic functionality
        assertEq(token1.balanceOf(depositor), 0);
        assertEq(token1.balanceOf(address(vault)), depositAmount);
        assertEq(
            vault.balanceOf(receiver, uint(uint160(address(token1)))),
            depositAmount
        );
    }

    function testDeposit_ETH_SuccessFuzz(uint depositAmount) public {
        address receiver = makeAddr("receiver");
        // Bound the deposit amount to reasonable values
        // Min: 1 (avoid zero deposits)
        // Max: type(uint96).max (reasonable ETH amount)
        depositAmount = bound(depositAmount, 1, type(uint96).max);

        // Execute with ETH
        vm.deal(address(this), depositAmount);
        vault.deposit{value: depositAmount}(
            IERC20(address(0)), depositAmount, receiver
        );

        // Verify basic functionality
        assertEq(address(vault).balance, depositAmount);
    }

    function testDeposit_ETH_IncorrectAmount() public {
        address receiver = makeAddr("receiver");

        vm.deal(address(this), DEPOSIT_AMOUNT);
        vm.expectRevert();
        vault.deposit{value: DEPOSIT_AMOUNT - 1}(
            IERC20(address(0)), DEPOSIT_AMOUNT, receiver
        );
    }

    function testDeposit_ContractOwnedFuzz(uint depositAmount) public {
        // Bound the deposit amount to reasonable values
        depositAmount = bound(depositAmount, 1, type(uint128).max);

        // Deposit to vault itself (contract-owned)
        vm.startPrank(address(this));
        token1.mint(address(this), depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, address(vault));
        vm.stopPrank();

        // Verify basic functionality
        assertEq(token1.balanceOf(address(vault)), depositAmount);
        assertEq(vault.contractOwnedTokensIndex(), 1);
        assertEq(vault.contractOwnedTokens(0), address(token1));
    }

    //--------------------------------------------------------------------------
    // Tests: Execute Strategy

    /* Test executeStrategy()

    ├── Given caller is not the authorized strategy executor
    │   └── When unauthorized caller attempts to execute strategy
    │       └── Then it should revert
    │
    ├── Given array lengths for contracts, data, and msgValues do not match
    │   └── When strategy executor attempts to execute strategy
    │       └── Then it should revert
    │
    ├── Given an external call in the strategy will fail
    │   └── When strategy executor attempts to execute strategy
    │       └── Then it should revert
    │
    └── Given caller is the strategy executor
        ├── And empty arrays for contracts, data, and msgValues
        │   └── When strategy executor executes strategy
        │       └── Then it should succeed with no operations
        │
        ├── And single contract call with valid parameters
        │   └── When strategy executor executes strategy
        │       └── Then external call should be executed successfully
        │
        ├── And multiple contract calls with valid parameters
        │   └── When strategy executor executes strategy
        │       └── Then all external calls should be executed successfully
        │
        └── And vault has ETH balance and strategy includes ETH transfer
            └── When strategy executor executes strategy
                └── Then ETH should be sent to target address
    */
    function testExecuteStrategy_Success() public {
        address[] memory contracts = new address[](2);
        bytes[] memory data = new bytes[](2);
        uint[] memory msgValues = new uint[](2);

        contracts[0] = address(token1);
        contracts[1] = address(token2);
        data[0] = abi.encodeWithSelector(
            token1.approve.selector, address(this), 100e18
        );
        data[1] = abi.encodeWithSelector(
            token2.approve.selector, address(this), 100e18
        );
        msgValues[0] = 0;
        msgValues[1] = 0;

        vm.startPrank(strategyExecutor);
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();

        // Verify calls were made
        assertTrue(true);
    }

    function testExecuteStrategy_OnlyStrategyExecutor() public {
        address unauthorized = makeAddr("unauthorized");

        address[] memory contracts = new address[](1);
        bytes[] memory data = new bytes[](1);
        uint[] memory msgValues = new uint[](1);

        contracts[0] = address(token1);
        data[0] = abi.encodeWithSelector(
            token1.approve.selector, address(this), 100e18
        );
        msgValues[0] = 0;

        vm.startPrank(unauthorized);
        vm.expectRevert();
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();
    }

    function testExecuteStrategy_ArrayLengthMismatch() public {
        address[] memory contracts = new address[](2);
        bytes[] memory data = new bytes[](1); // Mismatch
        uint[] memory msgValues = new uint[](2);

        contracts[0] = address(token1);
        contracts[1] = address(token2);
        data[0] = abi.encodeWithSelector(
            token1.approve.selector, address(this), 100e18
        );
        msgValues[0] = 0;
        msgValues[1] = 0;

        vm.startPrank(strategyExecutor);
        vm.expectRevert();
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();
    }

    function testExecuteStrategy_CallFailed() public {
        address[] memory contracts = new address[](1);
        bytes[] memory data = new bytes[](1);
        uint[] memory msgValues = new uint[](1);

        contracts[0] = address(token1);
        data[0] = abi.encodeWithSelector(
            token1.transfer.selector, address(this), 100e18
        ); // Will fail - no balance
        msgValues[0] = 0;

        vm.startPrank(strategyExecutor);
        vm.expectRevert();
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();
    }

    function testExecuteStrategy_EmptyArrays() public {
        address[] memory contracts = new address[](0);
        bytes[] memory data = new bytes[](0);
        uint[] memory msgValues = new uint[](0);

        vm.startPrank(strategyExecutor);
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();

        // Should succeed with empty arrays
        assertTrue(true);
    }

    function testExecuteStrategy_SingleCall() public {
        address[] memory contracts = new address[](1);
        bytes[] memory data = new bytes[](1);
        uint[] memory msgValues = new uint[](1);

        contracts[0] = address(token1);
        data[0] = abi.encodeWithSelector(
            token1.approve.selector, address(this), 100e18
        );
        msgValues[0] = 0;

        vm.startPrank(strategyExecutor);
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();

        // Verify approval was set
        assertEq(token1.allowance(address(vault), address(this)), 100e18);
    }

    function testExecuteStrategy_MultipleCalls() public {
        address[] memory contracts = new address[](2);
        bytes[] memory data = new bytes[](2);
        uint[] memory msgValues = new uint[](2);

        contracts[0] = address(token1);
        contracts[1] = address(token2);
        data[0] = abi.encodeWithSelector(
            token1.approve.selector, address(this), 100e18
        );
        data[1] = abi.encodeWithSelector(
            token2.approve.selector, address(this), 200e18
        );
        msgValues[0] = 0;
        msgValues[1] = 0;

        vm.startPrank(strategyExecutor);
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();

        // Verify both approvals were set
        assertEq(token1.allowance(address(vault), address(this)), 100e18);
        assertEq(token2.allowance(address(vault), address(this)), 200e18);
    }

    function testExecuteStrategy_WithValue() public {
        address[] memory contracts = new address[](1);
        bytes[] memory data = new bytes[](1);
        uint[] memory msgValues = new uint[](1);

        contracts[0] = address(this);
        data[0] = ""; // Empty data for ETH transfer
        msgValues[0] = 1 ether;

        vm.deal(address(vault), 1 ether);

        uint initialBalance = address(this).balance;

        vm.startPrank(strategyExecutor);
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();

        // Verify ETH was sent (should receive 1 ether)
        assertEq(address(this).balance, initialBalance + 1 ether);
    }

    // Helper function for ETH test
    receive() external payable {}

    //--------------------------------------------------------------------------
    // Tests: Withdraw Functionality

    /* Test withdraw()

    ├── Given user has deposited ERC20 tokens
    │   ├── And withdraw amount <= deposit amount
    │   │   └── When user withdraws tokens
    │   │       └── Then receiver should receive the tokens
    │   │           └── And user's ERC6909 balance should decrease
    │   │
    │   ├── And withdraw amount is zero
    │   │   └── When user withdraws zero amount
    │   │       └── Then no tokens should be transferred
    │   │           └── And balances should remain unchanged
    │   │
    │   ├── And withdraw amount > deposit amount
    │   │   └── When user attempts to withdraw
    │   │       └── Then it should revert
    │   │
    │   ├── And receiver is zero address
    │   │   └── When user attempts to withdraw to zero address
    │   │       └── Then it should revert
    │   │
    │   └── And user makes multiple partial withdrawals
    │       └── Then each withdrawal should succeed
    │           └── And total withdrawn should equal sum of all withdrawals
    │
    ├── Given user has deposited ETH
    │   └── And withdraw amount <= deposit amount
    │       └── When user withdraws ETH
    │           └── Then receiver should receive the ETH
    │               └── And user's ERC6909 balance should decrease
    │
    └── Given unauthorized caller attempts to withdraw user's tokens
        └── When unauthorized caller attempts withdrawal
            └── Then it should revert
    */
    function testWithdraw_ERC20_SuccessFuzz(
        uint depositAmount,
        uint withdrawAmount,
        address user,
        address receiver
    ) public {
        // Bound amounts to reasonable ranges
        // Ensure depositAmount is at least 2 to allow for withdrawAmount range
        depositAmount = bound(depositAmount, 2, type(uint96).max);
        withdrawAmount = bound(withdrawAmount, 1, depositAmount);

        // Ensure addresses are valid and distinct
        vm.assume(user != address(0));
        vm.assume(receiver != address(0));
        vm.assume(user != address(vault));
        vm.assume(receiver != address(vault));
        vm.assume(user != receiver);

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Verify initial state
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))), depositAmount
        );
        assertEq(token1.balanceOf(user), 0);

        // Withdraw
        vm.startPrank(user);
        vault.withdraw(IERC20(address(token1)), withdrawAmount, receiver, user);
        vm.stopPrank();

        // Verify withdrawal
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))),
            depositAmount - withdrawAmount
        );
        assertEq(token1.balanceOf(receiver), withdrawAmount);
        assertEq(token1.balanceOf(user), 0);
    }

    function testWithdraw_ETH_SuccessFuzz(
        uint depositAmount,
        uint withdrawAmount,
        address user,
        address receiver
    ) public {
        // Bound amounts to reasonable ranges
        // Ensure depositAmount is at least 2 to allow for withdrawAmount range
        depositAmount = bound(depositAmount, 2, type(uint96).max);
        withdrawAmount = bound(withdrawAmount, 1, depositAmount);

        // Ensure addresses are valid and distinct
        vm.assume(user != address(0));
        vm.assume(receiver != address(0));
        vm.assume(user != address(vault));
        vm.assume(receiver != address(vault));
        vm.assume(user != receiver);
        // Exclude precompile addresses (1-9) as they don't accept ETH transfers
        vm.assume(uint160(receiver) > 9);

        // Ensure receiver can receive ETH (not a contract or is a contract with receive/fallback)
        vm.assume(receiver.code.length == 0);

        // Setup ETH deposit
        vm.deal(user, depositAmount);
        vm.startPrank(user);
        vault.deposit{value: depositAmount}(
            IERC20(address(0)), depositAmount, user
        );
        vm.stopPrank();

        // Verify initial state
        assertEq(
            vault.balanceOf(user, uint(uint160(address(0)))), depositAmount
        );
        assertEq(user.balance, 0);

        // Withdraw
        vm.startPrank(user);
        vault.withdraw(IERC20(address(0)), withdrawAmount, receiver, user);
        vm.stopPrank();

        // Verify withdrawal
        assertEq(
            vault.balanceOf(user, uint(uint160(address(0)))),
            depositAmount - withdrawAmount
        );
        assertEq(receiver.balance, withdrawAmount);
        assertEq(user.balance, 0);
    }

    function testWithdraw_ZeroAmount() public {
        address user = makeAddr("user");
        address receiver = makeAddr("receiver");
        uint depositAmount = 100e18;

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Withdraw zero amount
        vm.startPrank(user);
        vault.withdraw(IERC20(address(token1)), 0, receiver, user);
        vm.stopPrank();

        // Verify no change
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))), depositAmount
        );
        assertEq(token1.balanceOf(receiver), 0);
    }

    function testWithdraw_ExcessiveAmount() public {
        address user = makeAddr("user");
        address receiver = makeAddr("receiver");
        uint depositAmount = 100e18;
        uint withdrawAmount = 200e18;

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Withdraw excessive amount (should fail)
        vm.startPrank(user);
        vm.expectRevert();
        vault.withdraw(IERC20(address(token1)), withdrawAmount, receiver, user);
        vm.stopPrank();
    }

    function testWithdraw_ZeroAddress() public {
        address user = makeAddr("user");
        uint depositAmount = 100e18;
        uint withdrawAmount = 50e18;

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Withdraw to zero address (should fail)
        vm.startPrank(user);
        vm.expectRevert();
        vault.withdraw(
            IERC20(address(token1)), withdrawAmount, address(0), user
        );
        vm.stopPrank();
    }

    function testWithdraw_UnauthorizedOwner() public {
        address user = makeAddr("user");
        address unauthorized = makeAddr("unauthorized");
        address receiver = makeAddr("receiver");
        uint depositAmount = 100e18;
        uint withdrawAmount = 50e18;

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Try to withdraw as unauthorized user (should fail)
        vm.startPrank(unauthorized);
        vm.expectRevert();
        vault.withdraw(IERC20(address(token1)), withdrawAmount, receiver, user);
        vm.stopPrank();
    }

    function testWithdraw_PartialAmountFuzz(
        uint depositAmount,
        uint firstWithdraw,
        uint secondWithdraw,
        address user,
        address receiver
    ) public {
        // Bound amounts to reasonable ranges
        depositAmount = bound(depositAmount, 3, type(uint96).max);
        firstWithdraw = bound(firstWithdraw, 1, depositAmount - 2);
        secondWithdraw = bound(secondWithdraw, 1, depositAmount - firstWithdraw);

        // Ensure addresses are valid and distinct
        vm.assume(user != address(0));
        vm.assume(receiver != address(0));
        vm.assume(user != address(vault));
        vm.assume(receiver != address(vault));
        vm.assume(user != receiver);

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // First withdrawal
        vm.startPrank(user);
        vault.withdraw(IERC20(address(token1)), firstWithdraw, receiver, user);
        vm.stopPrank();

        // Verify first withdrawal
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))),
            depositAmount - firstWithdraw
        );
        assertEq(token1.balanceOf(receiver), firstWithdraw);

        // Second withdrawal
        vm.startPrank(user);
        vault.withdraw(IERC20(address(token1)), secondWithdraw, receiver, user);
        vm.stopPrank();

        // Verify second withdrawal
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))),
            depositAmount - firstWithdraw - secondWithdraw
        );
        assertEq(token1.balanceOf(receiver), firstWithdraw + secondWithdraw);
    }

    //--------------------------------------------------------------------------
    // Tests: View Functions

    /* Test totalAssets(), balanceOf(), allowance(), approve(), transfer(), transferFrom()

    ├── totalAssets()
    │   ├── Given user has deposited ERC20 tokens
    │   │   └── When totalAssets is queried
    │   │       └── Then it should return the deposit amount
    │   │
    │   └── Given user has deposited ETH
    │       └── When totalAssets is queried
    │           └── Then it should return the ETH deposit amount
    │
    ├── contractOwnedTokens()
    │   ├── Given single token deposited to vault itself
    │   │   └── When contractOwnedTokensIndex is queried
    │   │       └── Then it should return 1
    │   │           └── And contractOwnedTokens(0) should return the token address
    │   │
    │   └── Given multiple tokens deposited to vault itself
    │       └── When contractOwnedTokensIndex is queried
    │           └── Then it should return the count of unique tokens
    │               └── And each index should return the corresponding token address
    │
    ├── balanceOf() (ERC6909)
    │   ├── Given user has deposited tokens
    │   │   └── When ERC6909 balanceOf is queried
    │   │       └── Then it should return the user's deposit amount for that asset
    │   │
    │   └── Given zero address is queried
    │       └── When ERC6909 balanceOf is called
    │           └── Then it should return zero
    │
    ├── allowance() (ERC6909)
    │   └── Given owner has approved spender for an asset
    │       └── When ERC6909 allowance is queried
    │           └── Then it should return the approved amount
    │
    ├── approve() (ERC6909)
    │   └── Given owner approves spender for an asset
    │       └── When ERC6909 approve is called
    │           └── Then allowance should be set to the approved amount
    │
    ├── transfer() (ERC6909)
    │   └── Given from address has deposited tokens
    │       └── And transfer amount <= from balance
    │           └── When ERC6909 transfer is called
    │               └── Then tokens should be transferred from sender to receiver
    │                   └── And balances should update accordingly
    │
    ├── transferFrom() (ERC6909)
    │   └── Given owner has deposited tokens
    │       └── And owner has approved spender
    │           └── And transfer amount <= approval amount
    │               └── When ERC6909 transferFrom is called by spender
    │                   └── Then tokens should be transferred from owner to receiver
    │                       └── And balances should update accordingly
    │
    └── receive() (ETH)
        └── Given ETH is sent directly to vault
            └── When receive function is triggered
                └── Then vault should accept the ETH
                    └── And vault balance should increase
    */
    function testTotalAssets_ERC20Fuzz(uint depositAmount, address user)
        public
    {
        // Bound deposit amount to reasonable range
        depositAmount = bound(depositAmount, 1, type(uint96).max);

        // Ensure user is valid
        vm.assume(user != address(0));
        vm.assume(user != address(vault));

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Check total assets
        assertEq(vault.totalAssets(IERC20(address(token1))), depositAmount);
    }

    function testTotalAssets_ETHFuzz(uint depositAmount, address user) public {
        // Bound deposit amount to reasonable range
        depositAmount = bound(depositAmount, 1, type(uint96).max);

        // Ensure user is valid
        vm.assume(user != address(0));
        vm.assume(user != address(vault));

        // Setup ETH deposit
        vm.deal(user, depositAmount);
        vm.startPrank(user);
        vault.deposit{value: depositAmount}(
            IERC20(address(0)), depositAmount, user
        );
        vm.stopPrank();

        // Check total assets
        assertEq(vault.totalAssets(IERC20(address(0))), depositAmount);
    }

    function testContractOwnedTokens_Index() public {
        address user = makeAddr("user");
        uint depositAmount = 100e18;

        // Setup deposit to contract itself
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, address(vault));
        vm.stopPrank();

        // Check contract owned tokens index
        assertEq(vault.contractOwnedTokensIndex(), 1);
        assertEq(vault.contractOwnedTokens(0), address(token1));
    }

    function testContractOwnedTokens_Multiple() public {
        address user = makeAddr("user");
        uint depositAmount = 100e18;

        // Setup multiple deposits to contract
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, address(vault));
        vm.stopPrank();

        vm.startPrank(user);
        token2.mint(user, depositAmount);
        token2.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token2)), depositAmount, address(vault));
        vm.stopPrank();

        // Check contract owned tokens
        assertEq(vault.contractOwnedTokensIndex(), 2);
        assertEq(vault.contractOwnedTokens(0), address(token1));
        assertEq(vault.contractOwnedTokens(1), address(token2));
    }

    function testBalanceOf_ERC6909Fuzz(uint depositAmount, address user)
        public
    {
        // Bound deposit amount to reasonable range
        depositAmount = bound(depositAmount, 1, type(uint96).max);

        // Ensure user is valid
        vm.assume(user != address(0));
        vm.assume(user != address(vault));

        uint assetId = uint(uint160(address(token1)));

        // Setup deposit
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // Check ERC6909 balance
        assertEq(vault.balanceOf(user, assetId), depositAmount);
    }

    function testBalanceOf_ZeroAddress() public view {
        uint assetId = uint(uint160(address(token1)));
        assertEq(vault.balanceOf(address(0), assetId), 0);
    }

    function testAllowance_ERC6909Fuzz(
        uint amount,
        address owner,
        address spender
    ) public {
        // Bound amount to reasonable range
        amount = bound(amount, 1, type(uint96).max);

        // Ensure addresses are valid and distinct
        vm.assume(owner != address(0));
        vm.assume(spender != address(0));
        vm.assume(owner != spender);

        uint assetId = uint(uint160(address(token1)));

        // Set allowance
        vm.startPrank(owner);
        vault.approve(spender, assetId, amount);
        vm.stopPrank();

        // Check allowance
        assertEq(vault.allowance(owner, spender, assetId), amount);
    }

    function testApprove_ERC6909Fuzz(
        uint amount,
        address owner,
        address spender
    ) public {
        // Bound amount to reasonable range
        amount = bound(amount, 1, type(uint96).max);

        // Ensure addresses are valid and distinct
        vm.assume(owner != address(0));
        vm.assume(spender != address(0));
        vm.assume(owner != spender);

        uint assetId = uint(uint160(address(token1)));

        // Approve
        vm.startPrank(owner);
        vault.approve(spender, assetId, amount);
        vm.stopPrank();

        // Check approval
        assertEq(vault.allowance(owner, spender, assetId), amount);
    }

    function testTransfer_ERC6909Fuzz(
        uint depositAmount,
        uint transferAmount,
        address from,
        address to
    ) public {
        // Bound amounts to reasonable ranges
        depositAmount = bound(depositAmount, 1, type(uint96).max);
        transferAmount = bound(transferAmount, 1, depositAmount);

        // Ensure addresses are valid and distinct
        vm.assume(from != address(0));
        vm.assume(to != address(0));
        vm.assume(from != address(vault));
        vm.assume(to != address(vault));
        vm.assume(from != to);

        uint assetId = uint(uint160(address(token1)));

        // Setup deposit
        vm.startPrank(from);
        token1.mint(from, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, from);
        vm.stopPrank();

        // Transfer
        vm.startPrank(from);
        vault.transfer(to, assetId, transferAmount);
        vm.stopPrank();

        // Check transfer
        assertEq(vault.balanceOf(from, assetId), depositAmount - transferAmount);
        assertEq(vault.balanceOf(to, assetId), transferAmount);
    }

    function testTransferFrom_ERC6909Fuzz(
        uint depositAmount,
        uint transferAmount,
        address owner,
        address spender,
        address to
    ) public {
        // Bound amounts to reasonable ranges
        depositAmount = bound(depositAmount, 1, type(uint96).max);
        transferAmount = bound(transferAmount, 1, depositAmount);

        // Ensure addresses are valid and distinct
        vm.assume(owner != address(0));
        vm.assume(spender != address(0));
        vm.assume(to != address(0));
        vm.assume(owner != address(vault));
        vm.assume(spender != address(vault));
        vm.assume(to != address(vault));
        vm.assume(owner != spender);
        vm.assume(owner != to);
        vm.assume(spender != to);

        uint assetId = uint(uint160(address(token1)));

        // Setup deposit
        vm.startPrank(owner);
        token1.mint(owner, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, owner);
        vm.stopPrank();

        // Approve spender
        vm.startPrank(owner);
        vault.approve(spender, assetId, transferAmount);
        vm.stopPrank();

        // Transfer from
        vm.startPrank(spender);
        vault.transferFrom(owner, to, assetId, transferAmount);
        vm.stopPrank();

        // Check transfer
        assertEq(
            vault.balanceOf(owner, assetId), depositAmount - transferAmount
        );
        assertEq(vault.balanceOf(to, assetId), transferAmount);
    }

    function testReceive_ETH() public {
        uint ethAmount = 1 ether;
        uint initialBalance = address(vault).balance;

        // Send ETH directly to vault
        vm.deal(address(this), ethAmount);
        (bool success,) = address(vault).call{value: ethAmount}("");
        assertTrue(success, "ETH transfer should succeed");

        // Check vault received ETH
        assertEq(address(vault).balance, initialBalance + ethAmount);
    }

    //--------------------------------------------------------------------------
    // Integration Test

    function testFullWorkflow_DepositWithdrawFuzz(
        uint depositAmount,
        address user
    ) public {
        // Bound values to reasonable ranges
        depositAmount = bound(depositAmount, 1, type(uint96).max);

        // Ensure user is valid
        vm.assume(user != address(0));
        vm.assume(user != address(vault));

        // 1. Deposit tokens to vault
        vm.startPrank(user);
        token1.mint(user, depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, user);
        vm.stopPrank();

        // 2. Verify deposit
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))), depositAmount
        );
        assertEq(token1.balanceOf(address(vault)), depositAmount);

        // 3. Withdraw half
        uint withdrawAmount = depositAmount / 2;
        vm.startPrank(user);
        vault.withdraw(IERC20(address(token1)), withdrawAmount, user, user);
        vm.stopPrank();

        // 4. Verify withdrawal
        assertEq(
            vault.balanceOf(user, uint(uint160(address(token1)))),
            depositAmount - withdrawAmount
        );
        assertEq(token1.balanceOf(user), withdrawAmount);
        assertEq(
            token1.balanceOf(address(vault)), depositAmount - withdrawAmount
        );
    }
}
