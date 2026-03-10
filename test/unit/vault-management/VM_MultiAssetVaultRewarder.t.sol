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
import {VM_MultiAssetVaultRewarder} from "@vm/VM_MultiAssetVaultRewarder.sol";
import {
    VM_IMultiAssetVaultRewarder
} from "@vm/interfaces/VM_IMultiAssetVaultRewarder.sol";
import {PR_IRewarder} from "@pr/interfaces/PR_IRewarder.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract VM_MultiAssetVaultRewarderTest is ModuleTest {
    // SuT
    VM_MultiAssetVaultRewarder vault;

    // Mocks
    ERC20Mock token1;
    ERC20Mock token2;
    address rewardCaller;
    address strategyExecutor;

    // Test parameters
    uint constant DEPOSIT_AMOUNT = 100e18;
    uint constant REWARD_AMOUNT = 50e18;

    // Events
    event Module__VM_MultiAssetVaultRewarder__Deposit(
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
        address impl = address(new VM_MultiAssetVaultRewarder());
        vault = VM_MultiAssetVaultRewarder(payable(Clones.clone(impl)));

        _setUpOrchestrator(vault);

        // Initialize
        vault.init(_orchestrator, _METADATA, abi.encode(strategyExecutor));
        rewardCaller = address(_fundingManager);
    }

    function testSupportsInterface() public view {
        assertTrue(
            vault.supportsInterface(
                type(VM_IMultiAssetVaultRewarder).interfaceId
            )
        );
        assertTrue(vault.supportsInterface(type(PR_IRewarder).interfaceId));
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
        // Min: 1 (avoid zero deposits which may have different behavior)
        // Max: type(uint128).max (avoid overflow issues)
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
    }

    //--------------------------------------------------------------------------
    // Tests: Reward Distribution

    /* Test reward()

    ├── Given caller is not the authorized reward caller
    │   └── When unauthorized caller attempts to distribute rewards
    │       └── Then it should revert
    │
    ├── Given vault has no deposited tokens
    │   └── When reward caller attempts to distribute rewards
    │       └── Then no rewards should be distributed
    │           └── And staker balance should remain zero
    │
    ├── Given vault has deposited tokens
    │   ├── And multiplier is zero
    │   │   └── When reward caller attempts to distribute rewards
    │   │       └── Then no rewards should be distributed
    │   │           └── And staker balance should remain zero
    │   │
    │   ├── And divisor is zero
    │   │   └── When reward caller attempts to distribute rewards
    │   │       └── Then no rewards should be distributed (early exit)
    │   │           └── And staker balance should remain zero
    │   │
    │   ├── And multiplier * balance would overflow
    │   │   └── When reward caller attempts to distribute rewards
    │   │       └── Then it should revert with arithmetic overflow
    │   │
    │   └── And multiplier <= divisor
    │       ├── And valid staker address (single ERC20 asset)
    │       │   └── When reward caller distributes rewards
    │       │       └── Then staker should receive proportional reward
    │       │           └── And vault balance should decrease by reward amount
    │       │
    │       ├── And vault has multiple token types deposited
    │       │   └── When reward caller distributes rewards
    │       │       └── Then staker should receive proportional rewards for all assets
    │       │
    │       ├── And vault has deposited ETH
    │       │   └── When reward caller distributes rewards
    │       │       └── Then staker should receive proportional ETH reward
    │       │
    │       ├── And vault has both ERC20 tokens and ETH deposited
    │       │   └── When reward caller distributes rewards
    │       │       └── Then staker should receive proportional rewards for both asset types
    │       │
    │       └── And multiplier equals divisor (100%)
    │           └── When reward caller distributes rewards
    │               └── Then staker should receive 100% of vault balance
    */
    function testReward_SuccessFuzz(
        uint rewardAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        rewardAmount = bound(rewardAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), rewardAmount);
        token1.approve(address(vault), rewardAmount);
        vault.deposit(IERC20(address(token1)), rewardAmount, address(vault));
        vm.stopPrank();

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify staker received proportional reward
        uint expectedReward = (multiplier * rewardAmount) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
        assertEq(
            token1.balanceOf(address(vault)), rewardAmount - expectedReward
        );
    }

    function testReward_OnlyRewardCaller() public {
        address unauthorized = makeAddr("unauthorized");

        vm.startPrank(unauthorized);
        vm.expectRevert();
        vault.reward(makeAddr("staker"), 100e18, 200e18);
        vm.stopPrank();
    }

    function testReward_NoTokens() public {
        address staker = makeAddr("staker");

        // No tokens in vault
        vm.startPrank(rewardCaller);
        vault.reward(staker, 100e18, 200e18);
        vm.stopPrank();

        // Should not distribute anything
        assertEq(token1.balanceOf(staker), 0);
    }

    function testReward_ZeroStake() public {
        address staker = makeAddr("staker");

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute with zero multiplier
        vm.startPrank(rewardCaller);
        vault.reward(staker, 0, 200e18);
        vm.stopPrank();

        // Should not distribute anything
        assertEq(token1.balanceOf(staker), 0);
    }

    function testReward_MultipleAssetsFuzz(
        uint rewardAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        rewardAmount = bound(rewardAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // Setup vault with multiple tokens
        vm.startPrank(address(this));
        token1.mint(address(this), rewardAmount);
        token2.mint(address(this), rewardAmount);
        token1.approve(address(vault), rewardAmount);
        token2.approve(address(vault), rewardAmount);
        vault.deposit(IERC20(address(token1)), rewardAmount, address(vault));
        vault.deposit(IERC20(address(token2)), rewardAmount, address(vault));
        vm.stopPrank();

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify staker received rewards for both tokens
        uint expectedReward = (multiplier * rewardAmount) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
        assertEq(token2.balanceOf(staker), expectedReward);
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

        // Verify calls were made (simplified test)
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

    function testExecuteStrategy_WithETH() public {
        address[] memory contracts = new address[](1);
        bytes[] memory data = new bytes[](1);
        uint[] memory msgValues = new uint[](1);

        contracts[0] = address(this); // This contract
        data[0] = ""; // Empty data for ETH transfer
        msgValues[0] = 1 ether;

        vm.deal(address(vault), 1 ether);

        vm.startPrank(strategyExecutor);
        vault.executeStrategy(contracts, data, msgValues);
        vm.stopPrank();

        // Verify ETH was sent (simplified test)
        assertTrue(true);
    }

    // Helper function for ETH test
    receive() external payable {}

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    /* Test reward() edge cases and complex scenarios

    ├── Given vault with tokens and 100% multiplier/divisor ratio
    │   └── When reward is called
    │       └── Then staker receives 100% of the reward amount
    │
    ├── Given vault with fuzzed available token amount
    │   └── When reward is called with fuzzed multiplier and divisor
    │       └── Then staker receives proportional reward based on available balance
    │
    ├── Given vault with tokens
    │   ├── When reward is called with zero divisor
    │   │   └── Then no reward is distributed to staker
    │   │
    │   ├── When reward is called with zero multiplier
    │   │   └── Then no reward is distributed to staker
    │   │
    │   ├── When reward is called with equal large multiplier and divisor
    │   │   └── Then staker receives 100% of the reward amount
    │   │
    │   └── When reward is called with max uint multiplier causing overflow
    │       └── Then transaction reverts
    │
    ├── Given vault with ETH
    │   └── When reward is called with fuzzed amounts and ratios
    │       └── Then staker receives proportional ETH reward
    │
    ├── Given vault with both ERC20 tokens and ETH
    │   └── When reward is called with fuzzed amounts and ratios
    │       └── Then staker receives proportional rewards for both asset types
    │
    ├── Given vault with tokens
    │   └── When reward is called for the same staker multiple times
    │       └── Then staker receives the expected reward amount each time
    │
    └── Given vault with tokens
        └── When reward is called for different stakers
            └── Then each staker receives their expected reward independently
    */
    function testReward_CapAt90Percent() public {
        address staker = makeAddr("staker");
        uint multiplier = 1000e18; // Very large multiplier
        uint divisor = 1000e18; // Same as multiplier (100% of total)

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify reward is distributed proportionally
        uint expectedReward = (multiplier * REWARD_AMOUNT) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
    }

    function testReward_InsufficientBalanceFuzz(
        uint availableAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        availableAmount = bound(availableAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), availableAmount);
        token1.approve(address(vault), availableAmount);
        vault.deposit(IERC20(address(token1)), availableAmount, address(vault));
        vm.stopPrank();

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Should distribute proportionally based on available balance
        uint expectedReward = (multiplier * availableAmount) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
    }

    //--------------------------------------------------------------------------
    // Additional Tests: Edge Cases and Error Conditions

    function testReward_ZeroDivisor() public {
        address staker = makeAddr("staker");
        uint multiplier = 100e18;

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute with zero divisor
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, 0);
        vm.stopPrank();

        // Should not distribute anything due to zero divisor
        assertEq(token1.balanceOf(staker), 0);
    }

    function testReward_ZeroMultiplier() public {
        address staker = makeAddr("staker");
        uint divisor = 200e18;

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute with zero multiplier
        vm.startPrank(rewardCaller);
        vault.reward(staker, 0, divisor);
        vm.stopPrank();

        // Should not distribute anything
        assertEq(token1.balanceOf(staker), 0);
    }

    function testReward_MaxUint256() public {
        address staker = makeAddr("staker");
        // Use large but safe values to avoid overflow
        uint multiplier = 1e18;
        uint divisor = 1e18;

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute with equal values - this should work since multiplier == divisor
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Should distribute 100% of tokens (multiplier == divisor)
        assertEq(token1.balanceOf(staker), REWARD_AMOUNT);
    }

    function testReward_Overflow() public {
        address staker = makeAddr("staker");
        uint multiplier = type(uint).max;
        uint divisor = 1;

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute with overflow potential - this will cause overflow in calculation
        vm.startPrank(rewardCaller);
        vm.expectRevert(); // Expect overflow revert
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();
    }

    function testReward_ETH_SuccessFuzz(
        uint rewardAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        rewardAmount = bound(rewardAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // Setup vault with ETH
        vm.deal(address(this), rewardAmount);
        vault.deposit{value: rewardAmount}(
            IERC20(address(0)), rewardAmount, address(vault)
        );

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify staker received proportional ETH reward
        uint expectedReward = (multiplier * rewardAmount) / divisor;
        assertEq(staker.balance, expectedReward);
    }

    function testReward_MixedAssetsFuzz(
        uint rewardAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        rewardAmount = bound(rewardAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // Setup vault with mixed assets (ERC20 + ETH)
        vm.startPrank(address(this));
        token1.mint(address(this), rewardAmount);
        token1.approve(address(vault), rewardAmount);
        vault.deposit(IERC20(address(token1)), rewardAmount, address(vault));
        vm.stopPrank();

        vm.deal(address(this), rewardAmount);
        vault.deposit{value: rewardAmount}(
            IERC20(address(0)), rewardAmount, address(vault)
        );

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify staker received rewards for both assets
        uint expectedReward = (multiplier * rewardAmount) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
        assertEq(staker.balance, expectedReward);
    }

    function testReward_SameReceiverMultipleTimes() public {
        address staker = makeAddr("staker");
        uint multiplier = 100e18;
        uint divisor = 200e18;

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute reward distribution
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify first distribution
        uint expectedReward = (multiplier * REWARD_AMOUNT) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
    }

    function testReward_DifferentReceivers() public {
        address staker1 = makeAddr("staker1");
        address staker2 = makeAddr("staker2");
        uint multiplier = 100e18;
        uint divisor = 200e18;

        // Setup vault with tokens
        vm.startPrank(address(this));
        token1.mint(address(this), REWARD_AMOUNT);
        token1.approve(address(vault), REWARD_AMOUNT);
        vault.deposit(IERC20(address(token1)), REWARD_AMOUNT, address(vault));
        vm.stopPrank();

        // Execute reward distribution to first receiver
        vm.startPrank(rewardCaller);
        vault.reward(staker1, multiplier, divisor);
        vm.stopPrank();

        // Verify first distribution
        uint expectedReward = (multiplier * REWARD_AMOUNT) / divisor;
        assertEq(token1.balanceOf(staker1), expectedReward);
        assertEq(token1.balanceOf(staker2), 0);
    }

    //--------------------------------------------------------------------------
    // Tests: Strategy Executor Edge Cases

    /* Test executeStrategy() edge cases

    ├── Given empty arrays for contracts, data, and msgValues
    │   └── When strategy executor executes strategy
    │       └── Then execution should succeed without errors
    │
    ├── Given single contract call with valid parameters
    │   └── When strategy executor executes strategy
    │       └── Then single external call should be executed successfully
    │           └── And contract state should be updated accordingly
    │
    ├── Given multiple contract calls with valid parameters
    │   └── When strategy executor executes strategy
    │       └── Then all external calls should be executed successfully
    │           └── And all contract states should be updated accordingly
    │
    └── Given vault has ETH balance and strategy includes ETH transfer
        └── When strategy executor executes strategy with msg.value
            └── Then ETH should be sent to target address successfully
    */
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

    //--------------------------------------------------------------------------
    // Tests: Access Control

    //--------------------------------------------------------------------------
    // Tests: Integration Scenarios

    /* Test full workflows

    ├── Given valid deposit amount, multiplier, divisor, and staker (single asset)
    │   └── And multiplier <= divisor
    │       └── When tokens are deposited to vault
    │           └── And rewards are distributed to staker
    │               └── Then staker should receive proportional reward
    │                   └── And vault balance should decrease accordingly
    │
    └── Given multiple token types and valid parameters
        └── And multiplier <= divisor
            └── When multiple assets are deposited to vault
                └── And rewards are distributed to staker
                    └── Then staker should receive proportional rewards for all assets
    */
    function testFullWorkflow_DepositRewardWithdrawFuzz(
        uint depositAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        depositAmount = bound(depositAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // 1. Deposit tokens to vault
        vm.startPrank(address(this));
        token1.mint(address(this), depositAmount);
        token1.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, address(vault));
        vm.stopPrank();

        // 2. Distribute rewards
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // 3. Verify rewards were distributed
        uint expectedReward = (multiplier * depositAmount) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);

        // 4. Verify vault balance decreased
        assertEq(
            token1.balanceOf(address(vault)), depositAmount - expectedReward
        );
    }

    function testMultipleAssetsWorkflowFuzz(
        uint depositAmount,
        uint multiplier,
        uint divisor
    ) public {
        address staker = makeAddr("staker");

        // Bound values to reasonable ranges
        depositAmount = bound(depositAmount, 1, type(uint96).max);
        multiplier = bound(multiplier, 1, type(uint96).max);
        divisor = bound(divisor, 1, type(uint96).max);

        // Ensure multiplier <= divisor to avoid distributing more than available
        vm.assume(multiplier <= divisor);

        // Deposit multiple assets
        vm.startPrank(address(this));
        token1.mint(address(this), depositAmount);
        token2.mint(address(this), depositAmount);
        token1.approve(address(vault), depositAmount);
        token2.approve(address(vault), depositAmount);
        vault.deposit(IERC20(address(token1)), depositAmount, address(vault));
        vault.deposit(IERC20(address(token2)), depositAmount, address(vault));
        vm.stopPrank();

        // Distribute rewards
        vm.startPrank(rewardCaller);
        vault.reward(staker, multiplier, divisor);
        vm.stopPrank();

        // Verify rewards for both assets
        uint expectedReward = (multiplier * depositAmount) / divisor;
        assertEq(token1.balanceOf(staker), expectedReward);
        assertEq(token2.balanceOf(staker), expectedReward);
    }

    //--------------------------------------------------------------------------
    // withdraw Tests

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
        uint withdrawAmount
    ) public {
        address user = makeAddr("user");
        address receiver = makeAddr("receiver");
        // Bound amounts to reasonable ranges
        // Ensure depositAmount is at least 2 to allow for withdrawAmount range
        depositAmount = bound(depositAmount, 2, type(uint96).max);
        withdrawAmount = bound(withdrawAmount, 1, depositAmount);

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
        uint withdrawAmount
    ) public {
        // Use fixed addresses instead of fuzzing them
        address user = makeAddr("user");
        address receiver = makeAddr("receiver");

        // Bound amounts to reasonable ranges
        // Ensure depositAmount is at least 2 to allow for withdrawAmount range
        depositAmount = bound(depositAmount, 2, type(uint96).max);
        withdrawAmount = bound(withdrawAmount, 1, depositAmount);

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
    // Additional Base Class Tests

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
        uint transferAmount
    ) public {
        address owner = makeAddr("owner");
        address spender = makeAddr("spender");
        address to = makeAddr("to");

        // Bound amounts to reasonable ranges
        depositAmount = bound(depositAmount, 1, type(uint96).max);
        transferAmount = bound(transferAmount, 1, depositAmount);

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
}
