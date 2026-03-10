// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";
import {
    PR_IProportionalRewardStaking
} from "@pr/interfaces/PR_IProportionalRewardStaking.sol";

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

/**
 * @title   PR_ProportionalRewardStakingExternal Mock
 *
 * @notice  Mock version of PR_ProportionalRewardStakingExternal for testing purposes.
 *
 * @author  Mosaic
 */
contract PR_ProportionalRewardStakingExternal_Mock is
    CP_Module,
    PR_IProportionalRewardStakingExternal
{
    address internal _rewarder;
    ConfigDataWithoutRewardsToken internal _configDataWithoutRewardsToken;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId
                == type(PR_IProportionalRewardStakingExternal).interfaceId
            || super.supportsInterface(interfaceId);
    }

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        (_configDataWithoutRewardsToken) = abi.decode(
            configData_,
            (PR_IProportionalRewardStakingExternal.ConfigDataWithoutRewardsToken)
        );
    }

    function rewarder() external view override returns (address rewarder_) {
        rewarder_ = _rewarder;
    }

    function configData()
        external
        view
        override
        returns (PR_IProportionalRewardStaking.ConfigData memory configData_)
    {
        configData_ = PR_IProportionalRewardStaking.ConfigData({
            stakingToken: _configDataWithoutRewardsToken.stakingToken,
            rewardsToken: IERC20(address(0)),
            rewardRate: _configDataWithoutRewardsToken.rewardRate
        });
    }

    function setRewarder(address rewarder_) external {
        _rewarder = rewarder_;
    }

    /// @notice Stakes a given amount of tokens.
    /// @param   _amount The amount of tokens to stake.
    function stake(uint _amount) external {}

    /// @notice Withdraws a given amount of tokens.
    /// @param   _amount The amount of tokens to withdraw.
    /// @param   receiver The address of the receiver.
    function withdraw(uint _amount, address receiver) external {}

    /// @notice Claims the earned rewards for the caller.
    /// @param   receiver The address of the receiver.
    function claimReward(address receiver) external {}
}
