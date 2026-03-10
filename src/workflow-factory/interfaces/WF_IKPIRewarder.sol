// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title   Mosaic KPI Rewarder Workflow Factory Interface
 *
 * @notice  Interface for the KPI Rewarder Workflow Factory module that handles
 *          the creation of KPI-based reward workflows.
 *
 * @dev     This interface defines the structs, events, and errors for the KPI Rewarder
 *          Factory module, which manages the creation of KPI reward workflows.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface WF_IKPIRewarder {
    //--------------------------------------------------------------------------
    // Structs

    /// @notice Configuration struct for creating a KPI workflow.
    /// @param  stakingToken The address of the token used for staking.
    /// @param  oracleCurrency The address of the currency used for oracle bond.
    /// @param  defaultBond The default bond amount for oracle assertions.
    /// @param  optimisticOracle The address of the UMA Optimistic Oracle.
    /// @param  assertionLiveness The liveness period for assertions in seconds.
    struct KPIWorkflowConfig {
        address stakingToken;
        address rewardToken;
        address oracleCurrency;
        uint defaultBond;
        address optimisticOracle;
        uint64 assertionLiveness;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Invalid staking token address provided.
    error WF_KPIRewarder__InvalidStakingToken();

    /// @notice Invalid reward token address provided.
    error WF_KPIRewarder__InvalidRewardToken();

    /// @notice Invalid oracle currency address provided.
    error WF_KPIRewarder__InvalidOracleCurrency();

    /// @notice Invalid optimistic oracle address provided.
    error WF_KPIRewarder__InvalidOptimisticOracle();

    /// @notice Invalid assertion liveness period provided.
    error WF_KPIRewarder__InvalidAssertionLiveness();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a new KPI workflow is created.
    /// @param  orchestratorId The ID of the created orchestrator.
    /// @param  orchestrator The address of the created orchestrator.
    /// @param  kpiRewarder The address of the KPI rewarder module.
    /// @param  creator The address that created the workflow.
    /// @param  stakingToken The address of the staking token.
    event KPIWorkflowCreated(
        uint indexed orchestratorId,
        address indexed orchestrator,
        address indexed kpiRewarder,
        address creator,
        address stakingToken
    );

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Creates a KPI-based reward workflow.
    /// @param  config The configuration for the KPI workflow.
    /// @return orchestrator The address of the created orchestrator.
    /// @return kpiRewarder The address of the KPI rewarder module.
    function createKPIWorkflow(KPIWorkflowConfig calldata config)
        external
        returns (address orchestrator, address kpiRewarder);
}
