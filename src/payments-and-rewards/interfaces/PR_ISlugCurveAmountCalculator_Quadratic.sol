// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    PR_ISlugCurveAmountCalculator
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator.sol";

/**
 * @title   Mosaic Slug Curve Amount Calculator Quadratic
 *
 * @notice  This interface defines the specific implementation of the quadratic bonding curve formula.
 *
 * @dev     Specific implementation interface that extends the generic PR_ISlugCurveAmountCalculator
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.0.0
 *
 * @custom:mosaic-standard-version    v0.1.0
 *
 * @author  Mosaic
 */
interface PR_ISlugCurveAmountCalculator_Quadratic is
    PR_ISlugCurveAmountCalculator
{
    // ========================================================================
    // Inherits calcCurveAmount from PR_ISlugCurveAmountCalculator
    // No additional methods needed for this specific implementation
    // ========================================================================

    }
