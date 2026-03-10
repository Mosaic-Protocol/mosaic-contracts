// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal dependencies
import {T_Issuance} from "@token/T_Issuance.sol";

// Internal Interfaces
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";

/**
 * @title   Mosaic Launchpad Bonding Curve Factory Interface With Staking
 *
 * @notice  Interface for the Launchpad Bonding Curve Factory module that handles
 *          the creation of bonding curve workflows with staking confirmation.
 *
 * @dev     This interface defines the events and errors for the Launchpad BC Factory
 *          module, which manages the creation of bonding curve workflows after
 *          users confirm their staking.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface WF_ILaunchpadRequiresStaking is WF_ILaunchpad {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice Amount provided is below the minimum required threshold.
    error WF_Launchpad__AmountTooSmall();

    /// @notice Caller is not authorized to perform this action.
    error WF_Launchpad__InvalidSender();

    /// @notice Staking confirmation is required before creating a bonding curve.
    error WF_Launchpad__StakingNotConfirmed();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when staking is confirmed for a user.
    /// @param  staker The address of the staker who confirmed staking.
    /// @param  amount The amount staked.
    event StakingConfirmed(address indexed staker, uint amount);

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @notice Returns the number of bonding curve workflows created.
    /// @return The total count of bonding curve workflows.
    function bcWorkflowCount() external view returns (uint);

    /// @notice Returns the address of a bonding curve workflow by its ID.
    /// @param  id The ID of the bonding curve workflow.
    /// @return The address of the bonding curve workflow orchestrator.
    function bcWorkflowAddressById(uint id) external view returns (address);
}
