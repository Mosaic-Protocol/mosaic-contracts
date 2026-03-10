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
import {
    PR_ProportionalRewardStaking
} from "@pr/PR_ProportionalRewardStaking.sol";
import {
    PR_IProportionalRewardStaking
} from "@pr/interfaces/PR_IProportionalRewardStaking.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract PR_ProportionalRewardStakingTest is ModuleTest {
    // SuT
    PR_ProportionalRewardStaking stakingManager;

    // Mocks
    ERC20Mock stakingToken;
    ERC20Mock rewardsToken;

    // Test parameters
    uint constant STAKE_AMOUNT = 1000e18;
    uint constant REWARD_RATE = 1e18; // 1 token per second
    uint constant INITIAL_REWARD_SUPPLY = 1_000_000e18;

    // Events
    event PR_IProportionalRewardStaking__Staked(
        address indexed user, uint amount
    );
    event PR_IProportionalRewardStaking_Withdrawn(
        address indexed user, address indexed receiver, uint amount
    );
    event PR_IProportionalRewardStaking_RewardsClaimed(
        address indexed user, address indexed receiver, uint amount
    );

    function setUp() public {
        // Deploy mock tokens
        stakingToken = new ERC20Mock("Staking Token", "STAKE", 18);
        rewardsToken = new ERC20Mock("Rewards Token", "REWARD", 18);

        // Deploy staking manager
        address impl = address(new PR_ProportionalRewardStaking());
        stakingManager = PR_ProportionalRewardStaking(Clones.clone(impl));

        _setUpOrchestrator(stakingManager);

        // Prepare config data
        PR_IProportionalRewardStaking.ConfigData memory configData =
            PR_IProportionalRewardStaking.ConfigData({
                stakingToken: IERC20(address(stakingToken)),
                rewardsToken: IERC20(address(rewardsToken)),
                rewardRate: REWARD_RATE
            });

        // Initialize
        stakingManager.init(_orchestrator, _METADATA, abi.encode(configData));

        // Fund staking manager with rewards
        rewardsToken.mint(address(stakingManager), INITIAL_REWARD_SUPPLY);
    }

    function testSupportsInterface() public view {
        assertTrue(
            stakingManager.supportsInterface(
                type(PR_IProportionalRewardStaking).interfaceId
            )
        );
    }

    function testInit() public view override(ModuleTest) {
        // Verify configuration was stored correctly
        PR_IProportionalRewardStaking.ConfigData memory config =
            stakingManager.configData();

        assertEq(address(config.stakingToken), address(stakingToken));
        assertEq(address(config.rewardsToken), address(rewardsToken));
        assertEq(config.rewardRate, REWARD_RATE);

        // Verify initial state
        assertEq(stakingManager.totalSupply(), 0);
        assertEq(stakingManager.totalRewards(), 0);
        assertEq(stakingManager.updatedAt(), 0);
        assertEq(stakingManager.rewardPerTokenStored(), 0);
    }

    function testReinitFails() public override(ModuleTest) {
        PR_IProportionalRewardStaking.ConfigData memory configData =
            PR_IProportionalRewardStaking.ConfigData({
                stakingToken: IERC20(address(stakingToken)),
                rewardsToken: IERC20(address(rewardsToken)),
                rewardRate: REWARD_RATE
            });

        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        stakingManager.init(_orchestrator, _METADATA, abi.encode(configData));
    }

    //--------------------------------------------------------------------------
    // Tests: Staking Functionality

    /* Test stake()

    ├── Given valid stake amount
    │   └── When user stakes tokens
    │       └── Then tokens should be transferred to contract
    │           └── And user's balance should increase
    │           └── And total supply should increase
    │           └── And event should be emitted
    │
    ├── Given zero stake amount
    │   └── When user attempts to stake
    │       └── Then it should revert with InvalidAmount
    │
    └── Given multiple stakes from same user
        └── When user stakes multiple times
            └── Then balances should accumulate correctly
    */

    function testStake_Success() public {
        address user = makeAddr("user");

        // Setup
        stakingToken.mint(user, STAKE_AMOUNT);

        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);

        // Execute
        vm.expectEmit(true, true, true, true);
        emit PR_IProportionalRewardStaking__Staked(user, STAKE_AMOUNT);

        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Verify
        assertEq(stakingManager.balanceOf(user), STAKE_AMOUNT);
        assertEq(stakingManager.totalSupply(), STAKE_AMOUNT);
        assertEq(stakingToken.balanceOf(user), 0);
        assertEq(stakingToken.balanceOf(address(stakingManager)), STAKE_AMOUNT);
    }

    function testStake_SuccessFuzz(uint stakeAmount, address user) public {
        // Bound amounts
        stakeAmount = bound(stakeAmount, 1, type(uint96).max);

        // Ensure user is valid
        vm.assume(user != address(0));
        vm.assume(user != address(stakingManager));

        // Setup
        stakingToken.mint(user, stakeAmount);

        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), stakeAmount);

        // Execute
        stakingManager.stake(stakeAmount);
        vm.stopPrank();

        // Verify
        assertEq(stakingManager.balanceOf(user), stakeAmount);
        assertEq(stakingManager.totalSupply(), stakeAmount);
    }

    function testStake_RevertsOnZeroAmount() public {
        address user = makeAddr("user");

        vm.startPrank(user);
        vm.expectRevert(
            PR_IProportionalRewardStaking.Module__PR_ProportionalRewardStaking__InvalidAmount
                .selector
        );
        stakingManager.stake(0);
        vm.stopPrank();
    }

    function testStake_MultipleStakes() public {
        address user = makeAddr("user");
        uint firstStake = 100e18;
        uint secondStake = 200e18;

        // Setup
        stakingToken.mint(user, firstStake + secondStake);

        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), firstStake + secondStake);

        // First stake
        stakingManager.stake(firstStake);
        assertEq(stakingManager.balanceOf(user), firstStake);

        // Second stake
        stakingManager.stake(secondStake);
        assertEq(stakingManager.balanceOf(user), firstStake + secondStake);
        assertEq(stakingManager.totalSupply(), firstStake + secondStake);

        vm.stopPrank();
    }

    //--------------------------------------------------------------------------
    // Tests: Withdrawal Functionality

    /* Test withdraw()

    ├── Given user has staked tokens
    │   └── When user withdraws partial amount
    │       └── Then tokens should be transferred to receiver
    │           └── And user's balance should decrease
    │           └── And total supply should decrease
    │           └── And event should be emitted
    │
    ├── Given user withdraws full amount
    │   └── When user withdraws all staked tokens
    │       └── Then balance should become zero
    │
    ├── Given zero withdraw amount
    │   └── When user attempts to withdraw
    │       └── Then it should revert with InvalidAmount
    │
    └── Given insufficient balance
        └── When user attempts to withdraw more than staked
            └── Then it should revert with arithmetic error
    */

    function testWithdraw_Success() public {
        address user = makeAddr("user");
        address receiver = makeAddr("receiver");
        uint withdrawAmount = STAKE_AMOUNT / 2;

        // Setup: Stake first
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // Execute withdrawal
        vm.expectEmit(true, true, true, true);
        emit PR_IProportionalRewardStaking_Withdrawn(
            user, receiver, withdrawAmount
        );

        stakingManager.withdraw(withdrawAmount, receiver);
        vm.stopPrank();

        // Verify
        assertEq(stakingManager.balanceOf(user), STAKE_AMOUNT - withdrawAmount);
        assertEq(stakingManager.totalSupply(), STAKE_AMOUNT - withdrawAmount);
        assertEq(stakingToken.balanceOf(receiver), withdrawAmount);
    }

    function testWithdraw_SuccessFuzz(
        uint stakeAmount,
        uint withdrawAmount,
        address user,
        address receiver
    ) public {
        // Bound amounts
        stakeAmount = bound(stakeAmount, 2, type(uint96).max);
        withdrawAmount = bound(withdrawAmount, 1, stakeAmount);

        // Ensure addresses are valid
        vm.assume(user != address(0));
        vm.assume(receiver != address(0));
        vm.assume(user != address(stakingManager));
        vm.assume(receiver != address(stakingManager));

        // Setup: Stake first
        stakingToken.mint(user, stakeAmount);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), stakeAmount);
        stakingManager.stake(stakeAmount);

        // Execute withdrawal
        stakingManager.withdraw(withdrawAmount, receiver);
        vm.stopPrank();

        // Verify
        assertEq(stakingManager.balanceOf(user), stakeAmount - withdrawAmount);
        assertEq(stakingToken.balanceOf(receiver), withdrawAmount);
    }

    function testWithdraw_FullAmount() public {
        address user = makeAddr("user");

        // Setup: Stake first
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // Withdraw all
        stakingManager.withdraw(STAKE_AMOUNT, user);
        vm.stopPrank();

        // Verify
        assertEq(stakingManager.balanceOf(user), 0);
        assertEq(stakingManager.totalSupply(), 0);
        assertEq(stakingToken.balanceOf(user), STAKE_AMOUNT);
    }

    function testWithdraw_RevertsOnZeroAmount() public {
        address user = makeAddr("user");

        // Setup: Stake first
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // Try to withdraw zero
        vm.expectRevert(
            PR_IProportionalRewardStaking.Module__PR_ProportionalRewardStaking__InvalidAmount
                .selector
        );
        stakingManager.withdraw(0, user);
        vm.stopPrank();
    }

    function testWithdraw_RevertsOnInsufficientBalance() public {
        address user = makeAddr("user");

        // Setup: Stake first
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // Try to withdraw more than staked
        vm.expectRevert();
        stakingManager.withdraw(STAKE_AMOUNT + 1, user);
        vm.stopPrank();
    }

    //--------------------------------------------------------------------------
    // Tests: Reward Calculation

    /* Test reward calculations

    ├── Given no stakers
    │   └── When rewardPerToken is queried
    │       └── Then it should return stored value
    │
    ├── Given single staker
    │   └── When time passes
    │       └── Then earned rewards should increase linearly
    │
    ├── Given multiple stakers
    │   └── When rewards are calculated
    │       └── Then rewards should be distributed proportionally
    │
    └── Given staker claims and stakes more
        └── When reward calculation happens
            └── Then calculations should be accurate
    */

    function testRewardPerToken_NoStakers() public view {
        uint rewardPerToken = stakingManager.rewardPerToken();
        assertEq(rewardPerToken, 0);
    }

    function testRewardPerToken_SingleStaker() public {
        address user = makeAddr("user");

        // Setup: Stake
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Fast forward time
        vm.warp(block.timestamp + 100);

        // Check reward per token
        uint rewardPerToken = stakingManager.rewardPerToken();

        // Expected: (rewardRate * duration * 1e18) / totalSupply
        // = (1e18 * 100 * 1e18) / 1000e18 = 1e20 / 1000e18 = 0.1e18
        uint expected = (REWARD_RATE * 100 * 1e18) / STAKE_AMOUNT;
        assertEq(rewardPerToken, expected);
    }

    function testEarned_SingleStakerOverTime() public {
        address user = makeAddr("user");

        // Setup: Stake
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Fast forward 100 seconds
        vm.warp(block.timestamp + 100);

        // Check earned
        uint earned = stakingManager.earned(user);

        // Expected: rewardRate * duration = 1e18 * 100 = 100e18
        assertEq(earned, REWARD_RATE * 100);
    }

    function testEarned_MultipleStakers() public {
        address user1 = makeAddr("user1");
        address user2 = makeAddr("user2");
        uint stake1 = 600e18;
        uint stake2 = 400e18;

        // User 1 stakes
        stakingToken.mint(user1, stake1);
        vm.startPrank(user1);
        stakingToken.approve(address(stakingManager), stake1);
        stakingManager.stake(stake1);
        vm.stopPrank();

        // User 2 stakes
        stakingToken.mint(user2, stake2);
        vm.startPrank(user2);
        stakingToken.approve(address(stakingManager), stake2);
        stakingManager.stake(stake2);
        vm.stopPrank();

        // Fast forward 100 seconds
        vm.warp(block.timestamp + 100);

        // Check earned for both users
        uint earned1 = stakingManager.earned(user1);
        uint earned2 = stakingManager.earned(user2);

        // Total rewards = 100e18
        // User1 should get 60%, User2 should get 40%
        assertEq(earned1, 60e18);
        assertEq(earned2, 40e18);
    }

    //--------------------------------------------------------------------------
    // Tests: Claim Rewards

    /* Test claimReward()

    ├── Given user has earned rewards
    │   └── When user claims rewards
    │       └── Then rewards should be transferred
    │           └── And user's rewards should be reset
    │           └── And event should be emitted
    │
    ├── Given user has no rewards
    │   └── When user claims
    │       └── Then no tokens should be transferred
    │
    └── Given user claims to different receiver
        └── When claim happens
            └── Then receiver should get the rewards
    */

    function testClaimReward_Success() public {
        address user = makeAddr("user");

        // Setup: Stake and wait
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Fast forward 100 seconds
        vm.warp(block.timestamp + 100);

        uint earnedBefore = stakingManager.earned(user);
        assertTrue(earnedBefore > 0);

        // Claim
        vm.startPrank(user);
        vm.expectEmit(true, true, true, true);
        emit PR_IProportionalRewardStaking_RewardsClaimed(
            user, user, earnedBefore
        );

        stakingManager.claimReward(user);
        vm.stopPrank();

        // Verify
        assertEq(rewardsToken.balanceOf(user), earnedBefore);
        assertEq(stakingManager.rewards(user), 0);
    }

    function testClaimReward_ToReceiver() public {
        address user = makeAddr("user");
        address receiver = makeAddr("receiver");

        // Setup: Stake and wait
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Fast forward
        vm.warp(block.timestamp + 100);

        uint earnedBefore = stakingManager.earned(user);

        // Claim to receiver
        vm.prank(user);
        stakingManager.claimReward(receiver);

        // Verify receiver got rewards
        assertEq(rewardsToken.balanceOf(receiver), earnedBefore);
        assertEq(rewardsToken.balanceOf(user), 0);
    }

    function testClaimReward_NoRewards() public {
        address user = makeAddr("user");

        // Claim without staking
        vm.prank(user);
        stakingManager.claimReward(user);

        // No rewards transferred
        assertEq(rewardsToken.balanceOf(user), 0);
    }

    //--------------------------------------------------------------------------
    // Tests: Integration Workflows

    /* Test full workflows

    ├── Given user stakes, waits, and claims
    │   └── When full workflow executes
    │       └── Then all operations should work correctly
    │
    ├── Given user stakes, withdraws partially, then claims
    │   └── When workflow executes
    │       └── Then rewards should be calculated correctly
    │
    └── Given multiple users with different timing
        └── When they interact with contract
            └── Then rewards should be fair and accurate
    */

    function testFullWorkflow_StakeWaitClaim() public {
        address user = makeAddr("user");
        uint duration = 1000; // seconds

        // 1. Stake
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // 2. Wait
        vm.warp(block.timestamp + duration);

        // 3. Verify earned
        uint earned = stakingManager.earned(user);
        assertEq(earned, REWARD_RATE * duration);

        // 4. Claim
        stakingManager.claimReward(user);

        // 5. Verify claim
        assertEq(rewardsToken.balanceOf(user), REWARD_RATE * duration);
        assertEq(stakingManager.earned(user), 0);

        vm.stopPrank();
    }

    function testFullWorkflow_StakeWithdrawClaim() public {
        address user = makeAddr("user");
        uint duration = 1000;
        uint withdrawAmount = STAKE_AMOUNT / 2;

        // 1. Stake
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // 2. Wait and withdraw partial
        vm.warp(block.timestamp + duration);
        uint earnedBeforeWithdraw = stakingManager.earned(user);

        stakingManager.withdraw(withdrawAmount, user);

        // 3. Wait more
        vm.warp(block.timestamp + duration);

        // 4. Claim
        uint finalEarned = stakingManager.earned(user);
        stakingManager.claimReward(user);

        // 5. Verify
        assertEq(rewardsToken.balanceOf(user), finalEarned);
        assertTrue(finalEarned > earnedBeforeWithdraw);

        vm.stopPrank();
    }

    function testFullWorkflow_MultipleUsersSequential() public {
        address user1 = makeAddr("user1");
        address user2 = makeAddr("user2");

        // User 1 stakes
        stakingToken.mint(user1, STAKE_AMOUNT);
        vm.startPrank(user1);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Wait 100 seconds
        vm.warp(block.timestamp + 100);

        // User 2 stakes
        stakingToken.mint(user2, STAKE_AMOUNT);
        vm.startPrank(user2);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);
        vm.stopPrank();

        // Wait another 100 seconds
        vm.warp(block.timestamp + 100);

        // User 1 earned for 200 seconds, but only 100 at full rate
        // First 100s: 100e18 (full rewards)
        // Next 100s: 50e18 (half rewards, shared with user2)
        // Total: 150e18
        uint earned1 = stakingManager.earned(user1);
        assertEq(earned1, 150e18);

        // User 2 earned for 100 seconds at half rate
        uint earned2 = stakingManager.earned(user2);
        assertEq(earned2, 50e18);
    }

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    function testStake_UpdatesRewardCalculation() public {
        address user = makeAddr("user");

        // First stake
        stakingToken.mint(user, STAKE_AMOUNT * 2);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT * 2);
        stakingManager.stake(STAKE_AMOUNT);

        // Wait
        vm.warp(block.timestamp + 100);

        // Second stake should update rewards
        stakingManager.stake(STAKE_AMOUNT);

        // User should have earned rewards during first period
        assertTrue(stakingManager.earned(user) > 0);

        vm.stopPrank();
    }

    function testWithdraw_UpdatesRewardCalculation() public {
        address user = makeAddr("user");

        // Stake
        stakingToken.mint(user, STAKE_AMOUNT);
        vm.startPrank(user);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        stakingManager.stake(STAKE_AMOUNT);

        // Wait
        vm.warp(block.timestamp + 100);

        uint earnedBefore = stakingManager.earned(user);

        // Withdraw should update rewards
        stakingManager.withdraw(STAKE_AMOUNT / 2, user);

        // Earned should be stored in rewards mapping
        assertEq(stakingManager.rewards(user), earnedBefore);

        vm.stopPrank();
    }

    function testTotalRewards_TracksCorrectly() public {
        address user1 = makeAddr("user1");
        address user2 = makeAddr("user2");

        // User1 stakes
        stakingToken.mint(user1, STAKE_AMOUNT);
        vm.prank(user1);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        vm.prank(user1);
        stakingManager.stake(STAKE_AMOUNT);

        // Wait - user1 earns alone
        vm.warp(block.timestamp + 100);

        // User2 stakes - this updates user1's rewards
        stakingToken.mint(user2, STAKE_AMOUNT);
        vm.prank(user2);
        stakingToken.approve(address(stakingManager), STAKE_AMOUNT);
        vm.prank(user2);
        stakingManager.stake(STAKE_AMOUNT);

        // Check totalRewards after user2 stakes (user1's rewards should be stored)
        uint user1Rewards = stakingManager.rewards(user1);
        assertEq(stakingManager.totalRewards(), user1Rewards);

        // Wait more - both earn
        vm.warp(block.timestamp + 100);

        // User1 claims - this updates user2's pending rewards
        vm.prank(user1);
        stakingManager.claimReward(user1);

        // After user1 claims, totalRewards should only have user2's stored rewards
        uint user2StoredRewards = stakingManager.rewards(user2);
        assertEq(stakingManager.totalRewards(), user2StoredRewards);

        // User2 claims
        vm.prank(user2);
        stakingManager.claimReward(user2);

        // Total rewards should be zero after both claim
        assertEq(stakingManager.totalRewards(), 0);
    }
}
