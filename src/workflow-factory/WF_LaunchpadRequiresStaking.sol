// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_IExpectingPaymentCallback
} from "@pr/interfaces/PR_IExpectingPaymentCallback.sol";
import {
    VM_IQuadraticLaunchpadRequiresFactory
} from "@vm/interfaces/VM_IQuadraticLaunchpadRequiresFactory.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";
import {WF_Launchpad} from "@wf/WF_Launchpad.sol";

import {
    WF_ILaunchpadRequiresStaking
} from "@wf/interfaces/WF_ILaunchpadRequiresStaking.sol";
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";
/**
 * @title   Mosaic Launchpad Bonding Curve Factory
 *
 * @notice  Factory contract for creating bonding curve workflows with staking
 *          confirmation mechanism. Users must stake a minimum amount and confirm
 *          their staking before they can create a bonding curve workflow.
 *
 * @dev     Extends {CP_Module} and implements {PR_IExpectingPaymentCallback} to handle
 *          staking confirmations. Uses delegatecall to create orchestrators with
 *          custom sender context, ensuring proper workflow creation.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */

contract WF_LaunchpadRequiresStaking is
    WF_ILaunchpadRequiresStaking,
    WF_Launchpad,
    PR_IExpectingPaymentCallback
{
    /// @inheritdoc WF_Launchpad
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(WF_Launchpad)
        returns (bool)
    {
        return interfaceId == type(WF_ILaunchpadRequiresStaking).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev    The minimum amount of Launchpad that is required to create a BC workflow.
    uint public minAmount;

    /// @dev    Mapping of staker address to staking confirmation count.
    mapping(address => uint8) public stakingConfirmationCreditByOwner;

    /// @dev    Mapping of staker address to workflow count.
    mapping(address => uint8) public workflowCountByOwner;

    /// @dev    Mapping of bc id to workflow address.
    mapping(uint => address) public bcWorkflowAddressById;

    /// @dev    The number of staking confirmations.
    uint public bcWorkflowCount;

    /// @dev    Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc WF_Launchpad
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external override(WF_Launchpad) initializer {
        address orchestratorFactory_;

        (minAmount, orchestratorFactory_) =
            abi.decode(configData_, (uint, address));

        __WF_Launchpad_Init(orchestrator_, metadata, orchestratorFactory_);
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev    Modifier to ensure the caller is the funding manager.
    modifier onlyFundingManager() {
        _onlyFundingManager();
        _;
    }

    /// @dev    Modifier to ensure the amount meets the minimum requirement.
    /// @param  amount The amount to validate.
    modifier validAmount(uint amount) {
        _validAmount(amount);
        _;
    }

    /// @dev    Modifier to ensure the staker has confirmed their staking.
    /// @param  staker The address of the staker to check.
    modifier stakingConfirmed(address staker) {
        _stakingConfirmed(staker);
        _;
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev    Internal function to ensure the caller is the funding manager.
    function _onlyFundingManager() internal view {
        if (msg.sender != address(orchestrator().fundingManager())) {
            revert WF_Launchpad__InvalidSender();
        }
    }

    /// @dev    Internal function to ensure the amount meets the minimum requirement.
    /// @param  amount The amount to validate.
    function _validAmount(uint amount) internal view {
        if (amount < minAmount) {
            revert WF_Launchpad__AmountTooSmall();
        }
    }

    /// @dev    Internal function to ensure the staker has confirmed their staking.
    /// @param  staker The address of the staker to check.
    function _stakingConfirmed(address staker) internal view {
        if (
            stakingConfirmationCreditByOwner[staker]
                <= workflowCountByOwner[staker]
        ) {
            revert WF_Launchpad__StakingNotConfirmed();
        }
    }

    //--------------------------------------------------------------------------
    // Public Functions

    /// @notice Callback function called when a payment is expected for staking.
    /// @dev    Confirms the staking for the given staker if the amount meets requirements.
    /// @param  staker The address of the staker.
    /// @param  amount The amount being staked.
    function onExpectingPayment(
        address staker,
        address, /*paymentToken*/
        uint amount,
        uint, /*start*/
        uint, /*cliff*/
        uint /*end*/
    ) external onlyFundingManager validAmount(amount) {
        stakingConfirmationCreditByOwner[staker]++;
        emit StakingConfirmed(staker, amount);
    }

    /// @notice Creates a bonding curve workflow with the specified parameters.
    /// @dev    Creates a new orchestrator with funding manager, authorizer, and payment processor.
    /// @param  threshold The threshold for the bonding curve.
    /// @param  bondingCurveParams The parameters of the bonding curve.
    /// @param  issuanceTokenParams The parameters for the issuance token.
    /// @return orchestrator The orchestrator instance.
    /// @return issuanceToken The issuance token instance.
    function createWorkflow(
        uint threshold,
        uint vaultAllocationBps,
        address strategyExecutorAddress,
        PR_ILaunchpadCoordinatorBuilder
                .BondingCurveParams memory bondingCurveParams,
        IssuanceTokenParams memory issuanceTokenParams
    )
        public
        virtual
        override(WF_ILaunchpad, WF_Launchpad)
        stakingConfirmed(_msgSender())
        returns (CP_IWorkflowCoordinator orchestrator, T_Issuance issuanceToken)
    {
        (orchestrator, issuanceToken) = super.createWorkflow(
            threshold,
            vaultAllocationBps,
            strategyExecutorAddress,
            bondingCurveParams,
            issuanceTokenParams
        );

        address fundingManager = address(orchestrator.fundingManager());

        VM_IQuadraticLaunchpadRequiresFactory launchpad =
            VM_IQuadraticLaunchpadRequiresFactory(fundingManager);

        launchpad.confirmAsLaunchpadFactory();

        bcWorkflowAddressById[bcWorkflowCount] = address(orchestrator);
        bcWorkflowCount++;
        workflowCountByOwner[_msgSender()]++;
    }
}
