// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

/**
 * @title   Mosaic Staking Factory Interface
 *
 * @notice  Interface for the Staking Factory module that handles
 *          the creation of staking workflows.
 *
 * @dev     This interface defines the events, errors, and functions for the
 *          Staking Factory module, which manages the creation of staking workflows
 *          with configurable staking and reward tokens.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface WF_IStaking {
    //--------------------------------------------------------------------------
    // Structs

    /// @notice Configuration for creating a staking workflow.
    /// @param  stakingToken The address of the token users will stake.
    /// @param  rewardToken The address of the token distributed as rewards.
    struct StakingConfig {
        address stakingToken;
        address rewardToken;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Invalid staking token address provided.
    error WF_Staking__InvalidStakingToken();

    /// @notice Invalid reward token address provided.
    error WF_Staking__InvalidRewardToken();

    /// @notice Invalid reward amount provided (must be > 0).
    error WF_Staking__InvalidRewardAmount();

    /// @notice Invalid reward duration provided (must be > 0).
    error WF_Staking__InvalidRewardDuration();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a new staking workflow is created.
    /// @param  orchestrator The address of the created staking workflow orchestrator.
    /// @param  creator The address of the creator who initiated the workflow.
    /// @param  stakingToken The address of the staking token.
    /// @param  rewardToken The address of the reward token.
    event StakingWorkflowCreated(
        address indexed orchestrator,
        address indexed creator,
        address indexed stakingModule,
        address stakingToken,
        address rewardToken
    );

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Creates a new staking workflow with the specified configuration.
    /// @param  config The staking configuration parameters.
    /// @return orchestrator The created orchestrator instance.
    function createStakingWorkflow(StakingConfig memory config)
        external
        returns (CP_IWorkflowCoordinator orchestrator);
}
