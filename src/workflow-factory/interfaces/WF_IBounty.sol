// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title   Mosaic Bounty Factory Interface
 *
 * @notice  Interface for the Bounty Factory module that handles
 *          the creation of bounty workflows.
 *
 * @dev     This interface defines the structs, events, and errors for the Bounty
 *          Factory module, which manages the creation of bounty workflows
 *          with complete payment processing infrastructure.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface WF_IBounty {
    //--------------------------------------------------------------------------
    // Structs

    /// @notice Configuration struct for creating a Bounty workflow.
    /// @param  paymentToken The address of the token used for bounty payouts.
    struct BountyWorkflowConfig {
        address paymentToken;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Invalid payment token address provided.
    error WF_Bounty__InvalidPaymentToken();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a new Bounty workflow is created.
    /// @param  orchestratorId The ID of the created orchestrator.
    /// @param  orchestrator The address of the created orchestrator.
    /// @param  bountyClient The address of the bounty client module.
    /// @param  creator The address that created the workflow.
    /// @param  paymentToken The address of the payment token.
    event BountyWorkflowCreated(
        uint indexed orchestratorId,
        address indexed orchestrator,
        address indexed bountyClient,
        address creator,
        address paymentToken
    );

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Creates a bounty workflow.
    /// @param  config The configuration for the bounty workflow.
    /// @return orchestrator The address of the created orchestrator.
    /// @return bountyClient The address of the bounty client module.
    function createBountyWorkflow(BountyWorkflowConfig calldata config)
        external
        returns (address orchestrator, address bountyClient);
}
