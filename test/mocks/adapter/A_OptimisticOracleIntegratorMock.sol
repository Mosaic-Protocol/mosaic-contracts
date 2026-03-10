// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

import {
    A_OptimisticOracleIntegrator,
    A_IOptimisticOracleIntegrator
} from "@adapter/A_OptimisticOracleIntegrator.sol";

// External Dependencies
import {
    PR_IOracleAssertionListener
} from "@pr/interfaces/PR_IOracleAssertionListener.sol";
import {PR_IOptimisticOracle} from "@pr/interfaces/PR_IOptimisticOracle.sol";
import {L_AncillaryData} from "@lib/L_AncillaryData.sol";

contract A_OptimisticOracleIntegratorMock is A_OptimisticOracleIntegrator {
    function assertionResolvedCallback(
        bytes32 assertionId,
        bool assertedTruthfully
    ) public override {
        super.assertionResolvedCallback(assertionId, assertedTruthfully);
    }

    function assertionDisputedCallback(bytes32 assertionId) public override {
        // Do nothing
    }
}
