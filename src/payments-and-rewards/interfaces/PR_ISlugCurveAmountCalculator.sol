// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

/**
 * @title   Mosaic Slug Curve Amount Calculator Interface
 *
 * @notice  This interface defines the generic interface for calculating curve token amounts using bonding curve formulas.
 *
 * @dev     This is the base interface that all curve amount calculator implementations must follow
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
interface PR_ISlugCurveAmountCalculator is CP_IModule {
    /// @notice Calculate curve amount using quadratic formula
    /// @dev Helper to reduce stack depth in main function
    /// @param maxSupply_ Max supply from supplyConfig
    /// @param slugIndex_ Index of the slug
    /// @param totalSlugs_ Total number of slugs
    /// @return amount_ The calculated curve token amount
    function calculateQuadraticAmount(
        uint maxSupply_,
        uint slugIndex_,
        uint totalSlugs_
    ) external pure returns (uint amount_);
}
