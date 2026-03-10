// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Interfaces
import {
    PR_IProportionalRewardStaking
} from "@pr/interfaces/PR_IProportionalRewardStaking.sol";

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
interface PR_IProportionalRewardStakingExternal is
    PR_IProportionalRewardStaking
{
    //--------------------------------------------------------------------------
    // Structs

    /// @dev    Configuration data for the staking module.
    struct ConfigDataWithoutRewardsToken {
        IERC20 stakingToken;
        uint rewardRate;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Reverts when the caller is not the authorized reward caller.
    error Module__PR_ProportionalRewardStakingExternal__NotRewardCaller();

    /// @notice Reverts when the user has no staking balance.
    error Module__PR_ProportionalRewardStakingExternal__NoStakingBalance();

    /// @notice Reverts when the staking period has not yet ended.
    error Module__PR_ProportionalRewardStakingExternal__NotUnstakable();

    /// @notice Reverts when an invalid rewarder address is provided.
    error Module__PR_ProportionalRewardStakingExternal__InvalidRewarder();

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Returns the address of the rewarder contract.
    /// @return rewarder_ The address of the rewarder contract.
    function rewarder() external view returns (address rewarder_);
}
