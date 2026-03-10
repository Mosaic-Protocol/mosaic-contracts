// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

/**
 * @title   Mosaic Stake With External Reward Logic Module Interface
 *
 * @notice  Interface for a staking module that allows users to stake tokens and receive external rewards.
 *          This interface manages staking functionality with configurable minimum duration.
 *
 * @dev     Defines the interface for {PR_ProportionalRewardStakingExternal} contract.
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
interface PR_IProportionalRewardStaking {
    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a user stakes tokens.
    event PR_IProportionalRewardStaking__Staked(
        address indexed user, uint amount
    );

    /// @notice Emitted when a user withdraws tokens.
    event PR_IProportionalRewardStaking_Withdrawn(
        address indexed user, address indexed receiver, uint amount
    );

    /// @notice Emitted when a user claims rewards.
    event PR_IProportionalRewardStaking_RewardsClaimed(
        address indexed user, address indexed receiver, uint amount
    );

    //--------------------------------------------------------------------------
    // Structs

    /// @dev    Configuration data for the staking module.
    struct ConfigData {
        IERC20 stakingToken;
        IERC20 rewardsToken;
        uint rewardRate;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Reverts when the amount is invalid.
    error Module__PR_ProportionalRewardStaking__InvalidAmount();

    /// @notice Reverts when the staking token is invalid.
    error Module__PR_ProportionalRewardStaking__InvalidStakingToken();

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Returns the configuration data for the staking module.
    /// @return configData_ The configuration data.
    function configData() external view returns (ConfigData memory configData_);

    /// @notice Stakes a given amount of tokens.
    /// @param   amount_ The amount of tokens to stake.
    function stake(uint amount_) external;

    /// @notice Withdraws a given amount of tokens.
    /// @param   amount_ The amount of tokens to withdraw.
    /// @param   receiver_ The address of the receiver.
    function withdraw(uint amount_, address receiver_) external;

    /// @notice Claims the earned rewards for the caller.
    /// @param   receiver_ The address of the receiver.
    function claimReward(address receiver_) external;
}
