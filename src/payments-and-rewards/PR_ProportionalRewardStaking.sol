// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_IProportionalRewardStaking
} from "@pr/interfaces/PR_IProportionalRewardStaking.sol";

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic Stake With External Reward Logic Module
 *
 * @notice  A staking module that allows users to stake tokens and receive external rewards.
 *          This contract manages staking functionality with configurable minimum duration.
 *
 * @dev     Implements {PR_IProportionalRewardStakingExternal} interface.
 *          Users can stake tokens for a minimum duration and receive rewards from external sources.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.1.0
 *
 * @author  Mosaic
 */
contract PR_ProportionalRewardStaking is
    CP_Module,
    PR_IProportionalRewardStaking
{
    using SafeERC20 for IERC20;

    //--------------------------------------------------------------------------
    // Storage

    /// @notice Configuration data for the staking module
    PR_IProportionalRewardStaking.ConfigData internal _configData;

    /// @notice Minimum of last updated time and reward finish time
    uint public updatedAt;

    /// @notice Timestamp when the reward period ends. Zero means no end cap is enforced.
    ///         Set during init() from ConfigData.rewardFinishTime.
    uint public rewardFinishTime;

    /// @notice Sum of (reward rate * dt * 1e18 / total supply)
    uint public rewardPerTokenStored;

    /// @notice User address => rewardPerTokenStored
    mapping(address user => uint rewardPerTokenPaid) internal
        _userRewardPerTokenPaid;

    /// @notice User address => rewards to be claimed
    mapping(address user => uint rewardsAmount) internal _rewards;

    /// @notice Total rewards to be claimed
    uint public totalRewards;

    /// @notice Total staked
    uint public totalSupply;

    /// @notice User address => staked amount
    mapping(address user => uint balance) public balanceOf;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool supportsInterface_)
    {
        return interfaceId == type(PR_IProportionalRewardStaking).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata_,
        bytes memory configData_
    ) external virtual override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata_);

        (_configData) =
            abi.decode(configData_, (PR_IProportionalRewardStaking.ConfigData));
    }

    // ========================================================================
    // Modifiers

    /// @notice Modifier to update the reward for a given account.
    /// @param account_ The address of the account to update the reward for.
    modifier updateReward(address account_) {
        _updateReward(account_);
        _;
    }

    // ========================================================================
    // Internal Functions

    /// @notice Updates the reward for a given account.
    /// @param account_ The address of the account to update the reward for.
    function _updateReward(address account_) internal {
        rewardPerTokenStored = rewardPerToken();
        updatedAt = lastTimeRewardApplicable();
        if (account_ != address(0)) {
            uint earnedAmount = _newEarned(account_);
            _rewards[account_] += earnedAmount;
            totalRewards += earnedAmount;
            _userRewardPerTokenPaid[account_] = rewardPerTokenStored;
        }
    }

    // ========================================================================
    // Public Functions - Getter Functions

    //--------------------------------------------------------------------------
    // Configuration Getters

    /// @notice Returns the configuration data for the staking module.
    /// @return configData_ The configuration data.
    function configData()
        external
        view
        override
        returns (PR_IProportionalRewardStaking.ConfigData memory configData_)
    {
        configData_ = _configData;
    }

    /// @notice Returns the rewards amount for a user.
    /// @param   user_ The address of the user.
    /// @return rewardsAmount_ The rewards amount for the user.
    function rewards(address user_)
        external
        view
        returns (uint rewardsAmount_)
    {
        rewardsAmount_ = _rewards[user_];
    }

    /// @notice Returns the user reward per token paid.
    /// @param   user_ The address of the user.
    /// @return rewardPerTokenPaid_ The reward per token paid for the user.
    function userRewardPerTokenPaid(address user_)
        external
        view
        returns (uint rewardPerTokenPaid_)
    {
        rewardPerTokenPaid_ = _userRewardPerTokenPaid[user_];
    }

    //--------------------------------------------------------------------------
    // Public Functions - View Functions

    /// @notice Returns the last time the reward was applicable.
    /// @dev    Caps the return at rewardFinishTime to stop reward accumulation
    ///         after the reward period ends. Without this cap, rewards accrue
    ///         indefinitely and late stakers can claim inflated amounts.
    /// @return lastTime_ The last time the reward was applicable.
    function lastTimeRewardApplicable()
        public
        view
        virtual
        returns (uint lastTime_)
    {
        // Cap at rewardFinishTime if set; otherwise use current timestamp
        if (rewardFinishTime > 0 && block.timestamp > rewardFinishTime) {
            lastTime_ = rewardFinishTime;
        } else {
            lastTime_ = block.timestamp;
        }
    }

    /// @notice Sum of reward rate / total staked for each second.
    /// @dev    𝚺(reward rate * dt * 1e18 / total supply)
    ///         Previous "reward per token" is stored in the state variable rewardPerTokenStored
    ///         Current: adding rewardPerTokenStored with current reward rate
    ///         times duration since last update / total supply,
    ///         scaled up by 1e18 to prevent numbers rounding down to 0
    /// @return rewardPerToken_ The calculated reward per token.
    function rewardPerToken() public view returns (uint rewardPerToken_) {
        if (totalSupply == 0) {
            rewardPerToken_ = rewardPerTokenStored;
        } else {
            // Duration since last updated
            uint duration = lastTimeRewardApplicable() - updatedAt;
            // Current reward per token
            rewardPerToken_ = rewardPerTokenStored
                + (_configData.rewardRate * duration * 1e18) / totalSupply;
        }
    }

    //--------------------------------------------------------------------------
    // Public Functions - Mutating Functions

    //--------------------------------------------------------------------------
    // Staking Functions

    /// @notice Stakes a given amount of tokens.
    /// @param   amount_ The amount of tokens to stake.
    function stake(uint amount_) external virtual updateReward(_msgSender()) {
        if (amount_ == 0) {
            revert Module__PR_ProportionalRewardStaking__InvalidAmount();
        }
        _configData.stakingToken
            .safeTransferFrom(_msgSender(), address(this), amount_);
        balanceOf[_msgSender()] += amount_;
        totalSupply += amount_;
        emit PR_IProportionalRewardStaking__Staked(_msgSender(), amount_);
    }

    /// @notice Withdraws a given amount of tokens.
    /// @param   amount_ The amount of tokens to withdraw.
    /// @param   receiver_ The address of the receiver.
    function withdraw(uint amount_, address receiver_)
        external
        virtual
        updateReward(_msgSender())
    {
        if (amount_ == 0) {
            revert Module__PR_ProportionalRewardStaking__InvalidAmount();
        }
        balanceOf[_msgSender()] -= amount_;
        totalSupply -= amount_;
        _configData.stakingToken.safeTransfer(receiver_, amount_);
        emit PR_IProportionalRewardStaking_Withdrawn(
            _msgSender(), receiver_, amount_
        );
    }

    /// @notice Claims the earned rewards for the caller.
    /// @param   receiver_ The address of the receiver.
    function claimReward(address receiver_)
        external
        virtual
        updateReward(_msgSender())
    {
        uint amount = _rewards[_msgSender()];
        _rewards[_msgSender()] = 0;
        _transferRewards(receiver_, amount);
        totalRewards -= amount;
        emit PR_IProportionalRewardStaking_RewardsClaimed(
            _msgSender(), receiver_, amount
        );
    }

    //--------------------------------------------------------------------------
    // Public Functions - View Functions

    /// @notice Returns the earned amount of tokens for a given account.
    /// @param   account_ The address of the account to get the earned amount for.
    /// @return earnedAmount_ The earned amount of tokens.
    function earned(address account_) public view returns (uint earnedAmount_) {
        earnedAmount_ = _newEarned(account_) + _rewards[account_];
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    //--------------------------------------------------------------------------
    // Reward Calculation

    /// @notice Calculates the newly earned rewards for an account.
    /// @param   account_ The address of the account.
    /// @return earnedAmount_ The newly earned amount.
    function _newEarned(address account_)
        internal
        view
        returns (uint earnedAmount_)
    {
        earnedAmount_ =
        ((balanceOf[account_]
                    * (rewardPerToken() - _userRewardPerTokenPaid[account_]))
                / 1e18);
    }

    /// @notice Transfers the earned rewards to the receiver.
    /// @param   receiver_ The address of the receiver.
    /// @param   amount_ The amount of rewards to transfer.
    function _transferRewards(address receiver_, uint amount_)
        internal
        virtual
    {
        _configData.rewardsToken.safeTransfer(receiver_, amount_);
    }
}
