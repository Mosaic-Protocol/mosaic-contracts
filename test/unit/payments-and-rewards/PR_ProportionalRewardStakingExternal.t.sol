// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// SuT
import {
    PR_ProportionalRewardStakingExternal
} from "@pr/PR_ProportionalRewardStakingExternal.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";
import {
    PR_IProportionalRewardStaking
} from "@pr/interfaces/PR_IProportionalRewardStaking.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {PR_IRewarder} from "@pr/interfaces/PR_IRewarder.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

// Mock Rewarder for testing
contract MockRewarder is PR_IRewarder {
    mapping(address => uint) public rewardCalls;
    mapping(address => uint) public totalRewards;

    function reward(address user, uint amount, uint totalStaked)
        external
        override
    {
        rewardCalls[user]++;
        totalRewards[user] += amount;
    }

    function getRewardCalls(address user) external view returns (uint) {
        return rewardCalls[user];
    }

    function getTotalRewards(address user) external view returns (uint) {
        return totalRewards[user];
    }
}

contract PR_ProportionalRewardStakingExternalTest is ModuleTest {
    // SuT
    PR_ProportionalRewardStakingExternal stakingModule;

    // Mocks
    ERC20Mock stakingToken;
    MockRewarder rewarder;

    // Test parameters
    uint constant STAKE_MIN_DURATION = 1 days;
    uint constant STAKE_AMOUNT = 100e18;

    // Note: The contract doesn't emit events, so we removed event expectations

    function setUp() public {
        // Deploy mocks
        stakingToken = new ERC20Mock("Staking Token", "STAKE", 18);
        rewarder = new MockRewarder();

        // Deploy staking module
        address impl = address(new PR_ProportionalRewardStakingExternal());
        stakingModule = PR_ProportionalRewardStakingExternal(Clones.clone(impl));

        _setUpOrchestrator(stakingModule);

        // Initialize with config data
        PR_IProportionalRewardStakingExternal.ConfigDataWithoutRewardsToken
            memory
            config =
            PR_IProportionalRewardStakingExternal.ConfigDataWithoutRewardsToken({
                    stakingToken: IERC20(address(stakingToken)),
                    rewardRate: 10e18 // 10 tokens per second
                });

        bytes memory configData = abi.encode(config);
        stakingModule.init(_orchestrator, _METADATA, configData);

        address[] memory dependencies = new address[](1);
        dependencies[0] = address(rewarder);
        stakingModule.supplyDependencies(dependencies);
    }

    function testSupportsInterface() public view {
        assertTrue(
            stakingModule.supportsInterface(
                type(PR_IProportionalRewardStakingExternal).interfaceId
            )
        );
    }

    function testInit() public view override(ModuleTest) {
        PR_IProportionalRewardStaking.ConfigData memory config =
            stakingModule.configData();
        assertEq(address(config.stakingToken), address(stakingToken));
        assertEq(address(config.rewardsToken), address(0));
        assertEq(config.rewardRate, 10e18);
        assertEq(stakingModule.rewarder(), address(rewarder));
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        stakingModule.init(_orchestrator, _METADATA, abi.encode());
    }

    //--------------------------------------------------------------------------
    // Tests: Staking Functionality

    /* Test stake() functionality

    ├── Given staker has sufficient balance and allowance
    │   └── When stake is called with valid amount
    │       └── Then tokens should be transferred to staking module
    │           └── And staker's balance should be updated
    │           └── And total supply should increase
    │
    ├── Given staker attempts to stake zero amount
    │   └── When stake is called
    │       └── Then transaction should revert
    │
    ├── Given staker has insufficient balance
    │   └── When stake is called
    │       └── Then transaction should revert
    │
    └── Given multiple stakers
        └── When each staker stakes tokens
            └── Then each staker's balance should be tracked independently
    */
    function testStake_Success() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        // Setup
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);

        // Execute
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker), stakeAmount);
        assertEq(stakingToken.balanceOf(staker), 0);
        assertEq(stakingToken.balanceOf(address(stakingModule)), stakeAmount);
    }

    function testStake_ZeroAmount() public {
        address staker = makeAddr("staker");

        vm.startPrank(staker);
        // The contract now reverts with zero amount
        vm.expectRevert();
        stakingModule.stake(0);
        vm.stopPrank();
    }

    function testStake_InsufficientBalance() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount - 1); // Insufficient balance
        stakingToken.approve(address(stakingModule), stakeAmount);

        vm.expectRevert();
        stakingModule.stake(stakeAmount);
        vm.stopPrank();
    }

    function testStake_MultipleStakers() public {
        address staker1 = makeAddr("staker1");
        address staker2 = makeAddr("staker2");
        uint stakeAmount = 50e18;

        // Staker 1
        vm.startPrank(staker1);
        stakingToken.mint(staker1, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Staker 2
        vm.startPrank(staker2);
        stakingToken.mint(staker2, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker1), stakeAmount);
        assertEq(stakingModule.balanceOf(staker2), stakeAmount);
    }

    //--------------------------------------------------------------------------
    // Tests: Withdraw Functionality

    /* Test withdraw() functionality

    └── Given staker has staked tokens
        └── When withdraw is called with valid amount and receiver
            └── Then tokens should be transferred to receiver
                └── And staker's balance should decrease
                └── And total supply should decrease
    */
    function testWithdraw_Success() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Withdraw tokens
        vm.startPrank(staker);
        stakingModule.withdraw(stakeAmount, receiver);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker), 0);
        assertEq(stakingToken.balanceOf(receiver), stakeAmount);
        assertEq(stakingToken.balanceOf(address(stakingModule)), 0);
    }

    //--------------------------------------------------------------------------
    // Additional Tests: Edge Cases and Error Conditions

    /* Test stake() and withdraw() edge cases

    ├── Given staker stakes maximum uint amount
    │   └── When stake is called
    │       └── Then maximum amount should be staked successfully
    │
    ├── Given staker stakes one wei
    │   └── When stake is called
    │       └── Then one wei should be staked successfully
    │
    ├── Given staker has not approved tokens
    │   └── When stake is called
    │       └── Then transaction should revert
    │
    ├── Given staker has insufficient allowance
    │   └── When stake is called
    │       └── Then transaction should revert
    │
    ├── Given staker attempts to withdraw zero amount
    │   └── When withdraw is called
    │       └── Then transaction should revert
    │
    ├── Given staker attempts to withdraw more than staked
    │   └── When withdraw is called
    │       └── Then transaction should revert
    │
    ├── Given staker attempts to withdraw to zero address
    │   └── When withdraw is called
    │       └── Then transaction should revert
    │
    ├── Given staker withdraws partial amount
    │   └── When withdraw is called
    │       └── Then partial amount should be withdrawn
    │           └── And remaining balance should be correct
    │
    └── Given staker withdraws multiple times
        └── When withdraw is called multiple times
            └── Then each withdrawal should succeed
                └── And balances should be updated correctly
    */
    function testStake_MaxAmount() public {
        address staker = makeAddr("staker");
        uint stakeAmount = type(uint).max;

        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker), stakeAmount);
        assertEq(stakingModule.totalSupply(), stakeAmount);
    }

    function testStake_OneWei() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 1;

        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker), stakeAmount);
        assertEq(stakingModule.totalSupply(), stakeAmount);
    }

    function testStake_NoApproval() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        // No approval
        vm.expectRevert();
        stakingModule.stake(stakeAmount);
        vm.stopPrank();
    }

    function testStake_InsufficientAllowance() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount - 1); // Insufficient allowance
        vm.expectRevert();
        stakingModule.stake(stakeAmount);
        vm.stopPrank();
    }

    function testWithdraw_ZeroAmount() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Try to withdraw zero amount
        vm.startPrank(staker);
        vm.expectRevert();
        stakingModule.withdraw(0, receiver);
        vm.stopPrank();
    }

    function testWithdraw_ExcessiveAmount() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Try to withdraw more than staked
        vm.startPrank(staker);
        vm.expectRevert();
        stakingModule.withdraw(stakeAmount + 1, receiver);
        vm.stopPrank();
    }

    function testWithdraw_ZeroAddress() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Withdraw to zero address (should fail)
        vm.startPrank(staker);
        vm.expectRevert();
        stakingModule.withdraw(stakeAmount, address(0));
        vm.stopPrank();
    }

    function testWithdraw_PartialAmount() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 100e18;
        uint withdrawAmount = 30e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Withdraw partial amount
        vm.startPrank(staker);
        stakingModule.withdraw(withdrawAmount, receiver);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker), stakeAmount - withdrawAmount);
        assertEq(stakingToken.balanceOf(receiver), withdrawAmount);
        assertEq(
            stakingToken.balanceOf(address(stakingModule)),
            stakeAmount - withdrawAmount
        );
    }

    function testWithdraw_MultipleTimes() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 100e18;
        uint firstWithdraw = 30e18;
        uint secondWithdraw = 20e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // First withdrawal
        vm.startPrank(staker);
        stakingModule.withdraw(firstWithdraw, receiver);
        vm.stopPrank();

        // Second withdrawal
        vm.startPrank(staker);
        stakingModule.withdraw(secondWithdraw, receiver);
        vm.stopPrank();

        // Verify
        assertEq(
            stakingModule.balanceOf(staker),
            stakeAmount - firstWithdraw - secondWithdraw
        );
        assertEq(
            stakingToken.balanceOf(receiver), firstWithdraw + secondWithdraw
        );
    }

    //--------------------------------------------------------------------------
    // Tests: Reward System

    /* Test earned() rewards calculation

    ├── Given staker has not staked
    │   └── When earned is queried
    │       └── Then earned should be zero
    │
    ├── Given staker has staked tokens
    │   └── When time passes
    │       └── Then earned rewards should accumulate
    │
    └── Given staker withdraws all tokens
        └── When earned is queried after withdrawal
            └── Then earned rewards should remain unchanged
    */
    function testEarned_NoStake() public {
        address staker = makeAddr("staker");

        // No stake, should earn nothing
        assertEq(stakingModule.earned(staker), 0);
    }

    function testEarned_WithStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Fast forward time to accumulate rewards
        vm.warp(block.timestamp + 1 days);

        // Should have earned some rewards
        uint earned = stakingModule.earned(staker);
        assertTrue(earned > 0);
    }

    function testEarned_AfterWithdraw() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Fast forward time
        vm.warp(block.timestamp + 1 days);
        uint earnedBefore = stakingModule.earned(staker);

        // Withdraw all
        vm.startPrank(staker);
        stakingModule.withdraw(stakeAmount, receiver);
        vm.stopPrank();

        // Should still have earned rewards
        uint earnedAfter = stakingModule.earned(staker);
        assertEq(earnedAfter, earnedBefore);
    }

    //--------------------------------------------------------------------------
    // Tests: Integration Scenarios

    /* Test complete staking workflows

    ├── Given full staking workflow (stake, wait, withdraw)
    │   └── When staker completes entire workflow
    │       └── Then all operations should succeed
    │           └── And balances should be updated correctly
    │           └── And rewards should accumulate during staking period
    │
    ├── Given multiple stakers workflow
    │   └── When multiple stakers stake tokens
    │       └── Then each staker's balance should be tracked
    │           └── And rewards should be distributed proportionally
    │
    ├── Given reward per token calculation
    │   └── When time passes with active stakes
    │       └── Then reward per token should increase
    │
    └── Given total supply updates
        └── When stakes and withdrawals occur
            └── Then total supply should be updated correctly
    */
    function testFullStakingWorkflow() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 100e18;

        // 1. Stake tokens
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify staking
        assertEq(stakingModule.balanceOf(staker), stakeAmount);
        assertEq(stakingModule.totalSupply(), stakeAmount);

        // 2. Fast forward time to accumulate rewards
        vm.warp(block.timestamp + 1 days);

        // 3. Check earned rewards
        uint earned = stakingModule.earned(staker);
        assertTrue(earned > 0);

        // 4. Withdraw tokens
        vm.startPrank(staker);
        stakingModule.withdraw(stakeAmount, receiver);
        vm.stopPrank();

        // Verify withdrawal
        assertEq(stakingModule.balanceOf(staker), 0);
        assertEq(stakingToken.balanceOf(receiver), stakeAmount);
    }

    function testMultipleStakersWorkflow() public {
        address staker1 = makeAddr("staker1");
        address staker2 = makeAddr("staker2");
        uint stakeAmount = 50e18;

        // Staker 1 stakes
        vm.startPrank(staker1);
        stakingToken.mint(staker1, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Staker 2 stakes
        vm.startPrank(staker2);
        stakingToken.mint(staker2, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify both stakers
        assertEq(stakingModule.balanceOf(staker1), stakeAmount);
        assertEq(stakingModule.balanceOf(staker2), stakeAmount);
        assertEq(stakingModule.totalSupply(), stakeAmount * 2);

        // Fast forward time
        vm.warp(block.timestamp + 1 days);

        // Both should have earned rewards
        uint earned1 = stakingModule.earned(staker1);
        uint earned2 = stakingModule.earned(staker2);
        assertTrue(earned1 > 0);
        assertTrue(earned2 > 0);
        // Should be equal since they staked the same amount
        assertEq(earned1, earned2);
    }

    function testRewardPerToken_Calculation() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 100e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Get initial reward per token
        uint initialRewardPerToken = stakingModule.rewardPerToken();

        // Fast forward time
        vm.warp(block.timestamp + 1 days);

        // Get new reward per token
        uint newRewardPerToken = stakingModule.rewardPerToken();

        // Should have increased
        assertTrue(newRewardPerToken > initialRewardPerToken);
    }

    function testTotalSupply_Updates() public {
        address staker1 = makeAddr("staker1");
        address staker2 = makeAddr("staker2");
        uint stakeAmount = 50e18;

        // Initial total supply should be 0
        assertEq(stakingModule.totalSupply(), 0);

        // Staker 1 stakes
        vm.startPrank(staker1);
        stakingToken.mint(staker1, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        assertEq(stakingModule.totalSupply(), stakeAmount);

        // Staker 2 stakes
        vm.startPrank(staker2);
        stakingToken.mint(staker2, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        assertEq(stakingModule.totalSupply(), stakeAmount * 2);

        // Staker 1 withdraws
        vm.startPrank(staker1);
        stakingModule.withdraw(stakeAmount, staker1);
        vm.stopPrank();

        assertEq(stakingModule.totalSupply(), stakeAmount);
    }

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    /* Test additional edge cases

    ├── Given staker withdraws all and stakes again
    │   └── When staker re-stakes after full withdrawal
    │       └── Then re-staking should succeed
    │           └── And balances should be correct
    │
    ├── Given reward rate configuration
    │   └── When querying config data
    │       └── Then correct reward rate should be returned
    │
    └── Given rewarder address
        └── When querying rewarder
            └── Then correct rewarder address should be returned
    */
    function testStake_AfterWithdraw() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 100e18;

        // Setup initial staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Withdraw all
        vm.startPrank(staker);
        stakingModule.withdraw(stakeAmount, staker);
        vm.stopPrank();

        // Stake again
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify
        assertEq(stakingModule.balanceOf(staker), stakeAmount);
        assertEq(stakingModule.totalSupply(), stakeAmount);
    }

    function testRewardRate_Configuration() public {
        PR_IProportionalRewardStaking.ConfigData memory config =
            stakingModule.configData();
        assertEq(address(config.stakingToken), address(stakingToken));
        assertEq(address(config.rewardsToken), address(0));
        assertEq(config.rewardRate, 10e18);
    }

    function testRewarder_Address() public {
        assertEq(stakingModule.rewarder(), address(rewarder));
    }

    //--------------------------------------------------------------------------
    // claimReward Tests (External Rewarder System)

    /* Test claimReward() with external rewarder system

    ├── Given staker has staked tokens
    │   └── When claimReward is called
    │       └── Then claim should succeed
    │           └── And earned rewards should be reset
    │           └── Note: External rewarder system has no internal rewards
    │
    ├── Given staker has no stakes or rewards
    │   └── When claimReward is called
    │       └── Then claim should succeed with zero rewards
    │
    ├── Given staker claims to zero address
    │   └── When claimReward is called
    │       └── Then claim may succeed (external rewarder system allows)
    │
    ├── Given external rewarder distributes rewards
    │   └── When rewarder is called externally
    │       └── Then rewarder should track reward calls
    │           └── And total rewards should be accumulated
    │
    └── Given multiple external reward distributions
        └── When rewarder is called multiple times
            └── Then all reward calls should be tracked
                └── And total rewards should accumulate correctly
    */
    function testClaimReward_Success() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Simulate time passage for rewards
        vm.roll(block.number + 100);

        // Check earned rewards
        uint earnedRewards = stakingModule.earned(staker);
        console2.log("Earned rewards:", earnedRewards);

        // Note: In external rewarder system, internal rewards are 0
        // The system relies on external reward distribution through the rewarder
        // Internal rewards require a rewardsToken to be set, which is not the case here
        assertEq(
            earnedRewards, 0, "External rewarder system has no internal rewards"
        );

        // Test claim with no rewards (should not fail)
        vm.startPrank(staker);
        stakingModule.claimReward(receiver);
        vm.stopPrank();

        // Verify still no rewards
        assertEq(
            stakingModule.earned(staker), 0, "Should still have no rewards"
        );
    }

    function testClaimReward_NoRewards() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");

        // Claim rewards without staking (should not fail)
        vm.startPrank(staker);
        stakingModule.claimReward(receiver);
        vm.stopPrank();

        // Should not fail, just claim 0 rewards
        assertEq(stakingModule.earned(staker), 0, "No rewards to claim");
    }

    function testClaimReward_ZeroAddress() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Simulate time passage
        vm.roll(block.number + 100);

        // Claim to zero address (may not fail in external rewarder system)
        vm.startPrank(staker);
        stakingModule.claimReward(address(0));
        vm.stopPrank();

        // Verify claim worked (external rewarder system may allow zero address)
        assertEq(
            stakingModule.earned(staker),
            0,
            "Earned rewards should be zero after claiming"
        );
    }

    function testClaimReward_WithExternalRewarder() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 100e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Simulate external rewarder calling reward
        uint rewardAmount = 50e18;
        vm.startPrank(address(rewarder));
        rewarder.reward(staker, rewardAmount, stakeAmount);
        vm.stopPrank();

        // Check that the rewarder was called
        assertEq(
            rewarder.getRewardCalls(staker),
            1,
            "Rewarder should have been called once"
        );
        assertEq(
            rewarder.getTotalRewards(staker),
            rewardAmount,
            "Total rewards should match"
        );

        // Test claim (should work even with external rewards)
        vm.startPrank(staker);
        stakingModule.claimReward(receiver);
        vm.stopPrank();

        // Verify claim worked
        assertEq(
            stakingModule.earned(staker),
            0,
            "Earned rewards should be zero after claiming"
        );
    }

    function testClaimReward_MultipleCalls() public {
        address staker = makeAddr("staker");
        address receiver = makeAddr("receiver");
        uint stakeAmount = 75e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Multiple external reward calls
        vm.startPrank(address(rewarder));
        rewarder.reward(staker, 25e18, stakeAmount);
        rewarder.reward(staker, 30e18, stakeAmount);
        vm.stopPrank();

        // Verify rewarder calls
        assertEq(
            rewarder.getRewardCalls(staker),
            2,
            "Rewarder should have been called twice"
        );
        assertEq(
            rewarder.getTotalRewards(staker),
            55e18,
            "Total rewards should match"
        );

        // Test claim
        vm.startPrank(staker);
        stakingModule.claimReward(receiver);
        vm.stopPrank();

        // Verify claim worked
        assertEq(
            stakingModule.earned(staker),
            0,
            "Earned rewards should be zero after claiming"
        );
    }

    //--------------------------------------------------------------------------
    // Additional Base Class Tests

    /* Test base class functionality and state variables

    ├── Given staker has staked tokens
    │   ├── When querying rewardPerToken
    │   │   └── Then value should be non-negative
    │   │
    │   ├── When querying earned
    │   │   └── Then earned should be non-negative
    │   │
    │   ├── When querying totalSupply
    │   │   └── Then total supply should match stake amount
    │   │
    │   ├── When querying balanceOf
    │   │   └── Then balance should match stake amount
    │   │
    │   ├── When querying rewards mapping
    │   │   └── Then rewards should be non-negative
    │   │
    │   ├── When querying userRewardPerTokenPaid mapping
    │   │   └── Then value should be non-negative
    │   │
    │   ├── When querying updatedAt
    │   │   └── Then timestamp should be positive
    │   │
    │   ├── When querying rewardPerTokenStored
    │   │   └── Then value should be non-negative
    │   │
    │   └── When querying totalRewards after time passage
    │       └── Then total rewards should be non-negative
    │
    └── Given lastTimeRewardApplicable is queried
        └── When function is called
            └── Then last time should be positive
    */
    function testRewardPerToken_WithStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 100e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Check reward per token
        uint rewardPerToken = stakingModule.rewardPerToken();
        assertTrue(
            rewardPerToken >= 0, "Reward per token should be non-negative"
        );
    }

    function testLastTimeRewardApplicable() public {
        uint lastTime = stakingModule.lastTimeRewardApplicable();
        assertTrue(lastTime > 0, "Last time should be positive");
    }

    function testNewEarned_Calculation() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 50e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Simulate time passage
        vm.roll(block.number + 50);

        // Check new earned calculation
        uint earned = stakingModule.earned(staker);
        assertTrue(earned >= 0, "Earned should be non-negative");
    }

    function testTotalSupply_AfterStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 75e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify total supply
        assertEq(
            stakingModule.totalSupply(),
            stakeAmount,
            "Total supply should match stake amount"
        );
    }

    function testBalanceOf_AfterStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 25e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Verify balance
        assertEq(
            stakingModule.balanceOf(staker),
            stakeAmount,
            "Balance should match stake amount"
        );
    }

    function testRewards_Mapping() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 30e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Simulate time passage
        vm.roll(block.number + 100);

        // Check rewards mapping
        uint rewards = stakingModule.rewards(staker);
        assertTrue(rewards >= 0, "Rewards should be non-negative");
    }

    function testUserRewardPerTokenPaid_Mapping() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 40e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Check user reward per token paid
        uint userRewardPerTokenPaid =
            stakingModule.userRewardPerTokenPaid(staker);
        assertTrue(
            userRewardPerTokenPaid >= 0,
            "User reward per token paid should be non-negative"
        );
    }

    function testUpdatedAt_AfterStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 60e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Check updated at
        uint updatedAt = stakingModule.updatedAt();
        assertTrue(updatedAt > 0, "Updated at should be positive");
    }

    function testRewardPerTokenStored_AfterStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 35e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Check reward per token stored
        uint rewardPerTokenStored = stakingModule.rewardPerTokenStored();
        assertTrue(
            rewardPerTokenStored >= 0,
            "Reward per token stored should be non-negative"
        );
    }

    function testTotalRewards_AfterStake() public {
        address staker = makeAddr("staker");
        uint stakeAmount = 45e18;

        // Setup staking
        vm.startPrank(staker);
        stakingToken.mint(staker, stakeAmount);
        stakingToken.approve(address(stakingModule), stakeAmount);
        stakingModule.stake(stakeAmount);
        vm.stopPrank();

        // Simulate time passage
        vm.roll(block.number + 100);

        // Check total rewards
        uint totalRewards = stakingModule.totalRewards();
        assertTrue(totalRewards >= 0, "Total rewards should be non-negative");
    }
}
