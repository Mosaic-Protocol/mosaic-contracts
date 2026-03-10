// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_ISlugCurveAmountCalculator
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator.sol";
import {
    PR_ISlugCurveAmountCalculator_Quadratic
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator_Quadratic.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

/**
 * @title   Mosaic Slug Curve Amount Calculator Quadratic
 *
 * @notice  This module calculates the amount of curve tokens to be distributed
 *          based on the quadratic bonding curve formula.
 *
 * @dev     Specific implementation using quadratic formula: amount(n) = maxSupply × (totalSlugs - n)² / SUM(k²)
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.0.0
 *
 * @author  Mosaic
 */
contract PR_SlugCurveAmountCalculator_Quadratic is
    PR_ISlugCurveAmountCalculator_Quadratic,
    CP_Module
{
    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(PR_ISlugCurveAmountCalculator).interfaceId
            || interfaceId
                == type(PR_ISlugCurveAmountCalculator_Quadratic).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory /* configData */
    ) external override(CP_IModule, CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @notice Calculate curve amount using quadratic formula
    /// @dev Helper to reduce stack depth in main function
    /// @dev Quadratic Bonding Curve Formula (Normalized Series):
    ///      amount(n) = maxSupply × (totalSlugs - n)² / SUM(k²)
    ///      where SUM(k²) from k=1 to totalSlugs = totalSlugs × (totalSlugs+1) × (2×totalSlugs+1) / 6
    /// @param maxSupply_ Max supply from supplyConfig
    /// @param slugIndex_ Index of the slug
    /// @param totalSlugs_ Total number of slugs
    /// @return amount_ The calculated curve token amount
    function calculateQuadraticAmount(
        uint maxSupply_,
        uint slugIndex_,
        uint totalSlugs_
    ) public pure returns (uint amount_) {
        // remainingDistance = totalSlugs - slugIndex
        // This represents how many slugs remain from this position to the end
        uint remainingDistance = totalSlugs_ - slugIndex_;

        // remainingSquared = remainingDistance²
        uint remainingSquared = remainingDistance * remainingDistance;

        // sumOfSquares = totalSlugs × (totalSlugs+1) × (2×totalSlugs+1) / 6
        // This is the sum of k² from k=1 to totalSlugs (so total distribution = maxSupply)
        uint sumOfSquares =
            (totalSlugs_ * (totalSlugs_ + 1) * (2 * totalSlugs_ + 1)) / 6;

        // Avoid division by zero
        if (sumOfSquares == 0) {
            return 0;
        }

        // amount = maxSupply × remainingSquared / sumOfSquares
        // The distribution is quadratic: slugs closer to start get more tokens
        amount_ = (maxSupply_ * remainingSquared) / sumOfSquares;

        return amount_;
    }
}

