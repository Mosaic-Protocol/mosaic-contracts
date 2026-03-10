// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {PR_IRewarder} from "@pr/interfaces/PR_IRewarder.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";
import {
    PR_IProportionalRewardStaking
} from "@pr/interfaces/PR_IProportionalRewardStaking.sol";
import {
    PR_ProportionalRewardStaking
} from "@pr/PR_ProportionalRewardStaking.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";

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
contract PR_ProportionalRewardStakingExternal is
    PR_ProportionalRewardStaking,
    PR_IProportionalRewardStakingExternal,
    B_DependencyReceiver
{
    using SafeERC20 for IERC20;

    //--------------------------------------------------------------------------
    // Storage

    /// @notice Address of the rewarder contract that distributes rewards
    address internal _rewarder;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc PR_ProportionalRewardStaking
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external override(PR_ProportionalRewardStaking) initializer {
        __Module_init(orchestrator_, metadata);

        (PR_IProportionalRewardStakingExternal.ConfigDataWithoutRewardsToken
                memory config) = abi.decode(
            configData_,
            (PR_IProportionalRewardStakingExternal.ConfigDataWithoutRewardsToken)
        );

        _configData = PR_IProportionalRewardStaking.ConfigData({
            stakingToken: config.stakingToken,
            rewardsToken: IERC20(address(0)),
            rewardRate: config.rewardRate
        });
    }

    //--------------------------------------------------------------------------
    // Introspection

    /// @inheritdoc PR_ProportionalRewardStaking
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(PR_ProportionalRewardStaking)
        returns (bool supportsInterface_)
    {
        return interfaceId
                == type(PR_IProportionalRewardStakingExternal).interfaceId
            || interfaceId == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId);
    }

    /// @inheritdoc B_DependencyReceiver
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds, uint8 writeIndex)
    {
        (interfaceIds, writeIndex) =
            super._getDependencyInterfaceIds(extraSize_ + 1);
        interfaceIds[writeIndex] = type(PR_IRewarder).interfaceId;
        writeIndex++;
    }

    /// @inheritdoc B_DependencyReceiver
    function _supplyDependencies(address[] memory dependencies_)
        internal
        virtual
        override
        returns (uint8 readIndex)
    {
        readIndex = super._supplyDependencies(dependencies_);
        _rewarder = dependencies_[readIndex];
        readIndex++;
    }

    //--------------------------------------------------------------------------
    // Getters

    /// @notice Returns the address of the rewarder contract.
    /// @return rewarder_ The address of the rewarder contract.
    function rewarder() external view override returns (address rewarder_) {
        rewarder_ = _rewarder;
    }

    //--------------------------------------------------------------------------
    // Public Functions - Mutating Functions

    /// @notice Transfers the earned rewards to the receiver.
    /// @param   receiver_ The address of the receiver.
    /// @param   amount_ The amount of rewards to transfer.
    function _transferRewards(address receiver_, uint amount_)
        internal
        override
    {
        PR_IRewarder(_rewarder).reward(receiver_, amount_, totalRewards);
    }
}
