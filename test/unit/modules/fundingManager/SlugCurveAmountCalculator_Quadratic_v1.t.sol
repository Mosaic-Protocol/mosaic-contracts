// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import {ModuleTest} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";

import {
    PR_ISlugCurveAmountCalculator
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator.sol";
import {
    PR_ISlugCurveAmountCalculator_Quadratic
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator_Quadratic.sol";
import {
    PR_SlugCurveAmountCalculator_Quadratic
} from "@pr/PR_SlugCurveAmountCalculator_Quadratic.sol";

/* Test PR_SlugCurveAmountCalculator_Quadratic
    ├── Given supportsInterface(interfaceId) is called
    │   ├── And interfaceId is PR_ISlugCurveAmountCalculator
    │   │   └── When the function is called
    │   │       └── Then it should return true
    │   └── And interfaceId is PR_ISlugCurveAmountCalculator_Quadratic
    │       └── When the function is called
    │           └── Then it should return true
    ├── Given init() is called
    │   ├── When the function is called with valid orchestrator
    │   │   └── Then it should set orchestrator
    │   └── When init() is called again
    │       └── Then it should revert InvalidInitialization
    └── Given calculateQuadraticAmount(maxSupply_, slugIndex_, totalSlugs_) is called
        ├── And totalSlugs_ is 0
        │   └── When the function is called
        │       └── Then it should return 0
        ├── And totalSlugs_ is 1 and slugIndex_ is 0
        │   └── When the function is called
        │       └── Then it should return maxSupply_
        ├── And slugIndex_ equals totalSlugs_
        │   └── When the function is called
        │       └── Then it should return 0
        ├── And valid inputs (totalSlugs_ > 0, slugIndex_ < totalSlugs_)
        │   └── When the function is called
        │       └── Then it should return amount per quadratic formula
        └── And sum of amounts over slugIndex_ 0 to totalSlugs_-1
            └── When the function is called for each index
                └── Then the sum should equal maxSupply_
*/
contract PR_SlugCurveAmountCalculator_Quadratic_Test is ModuleTest {
    PR_SlugCurveAmountCalculator_Quadratic sut;

    function setUp() public {
        address impl = address(new PR_SlugCurveAmountCalculator_Quadratic());
        sut = PR_SlugCurveAmountCalculator_Quadratic(Clones.clone(impl));

        _setUpOrchestrator(sut);

        sut.init(_orchestrator, _METADATA, bytes(""));
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(address(sut.orchestrator()), address(_orchestrator));
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        sut.init(_orchestrator, _METADATA, bytes(""));
    }

    //--------------------------------------------------------------------------
    // Tests: supportsInterface

    function testPublicSupportsInterface_returnsTrueGivenPR_ISlugCurveAmountCalculator()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(
                type(PR_ISlugCurveAmountCalculator).interfaceId
            )
        );
    }

    function testPublicSupportsInterface_returnsTrueGivenPR_ISlugCurveAmountCalculator_Quadratic()
        public
        view
    {
        assertTrue(
            sut.supportsInterface(
                type(PR_ISlugCurveAmountCalculator_Quadratic).interfaceId
            )
        );
    }

    function testPublicSupportsInterface_returnsFalseGivenUnknownInterface()
        public
        view
    {
        assertFalse(sut.supportsInterface(0xffffffff));
    }

    //--------------------------------------------------------------------------
    // Tests: calculateQuadraticAmount

    function testPublicCalculateQuadraticAmount_returnsZeroGivenTotalSlugsZero()
        public
        view
    {
        uint amount = sut.calculateQuadraticAmount(1000e18, 0, 0);
        assertEq(amount, 0);
    }

    function testPublicCalculateQuadraticAmount_returnsMaxSupplyGivenOneSlugAndIndexZero()
        public
        view
    {
        uint maxSupply = 500e18;
        uint amount = sut.calculateQuadraticAmount(maxSupply, 0, 1);
        assertEq(amount, maxSupply);
    }

    function testPublicCalculateQuadraticAmount_returnsZeroGivenSlugIndexEqualsTotalSlugs()
        public
        view
    {
        uint amount = sut.calculateQuadraticAmount(1000e18, 3, 3);
        assertEq(amount, 0);
    }

    function testPublicCalculateQuadraticAmount_returnsExpectedAmountGivenValidInputs()
        public
        view
    {
        // totalSlugs_ = 2: sumOfSquares = 2*3*5/6 = 5
        // slugIndex_ = 0: remainingDistance = 2, remainingSquared = 4, amount = maxSupply * 4 / 5
        uint maxSupply = 100e18;
        uint amount = sut.calculateQuadraticAmount(maxSupply, 0, 2);
        assertEq(amount, 80e18); // 100 * 4 / 5 = 80

        amount = sut.calculateQuadraticAmount(maxSupply, 1, 2);
        assertEq(amount, 20e18); // 100 * 1 / 5 = 20
    }

    function testPublicCalculateQuadraticAmount_distributesMaxSupplyAcrossAllSlugs()
        public
        view
    {
        uint maxSupply = 1_000_000e18;
        uint totalSlugs = 10;
        uint totalSum = 0;

        for (uint slugIndex = 0; slugIndex < totalSlugs; slugIndex++) {
            totalSum += sut.calculateQuadraticAmount(
                maxSupply, slugIndex, totalSlugs
            );
        }

        // Integer division truncation may cause sum to be slightly less than maxSupply
        assertApproxEqRel(totalSum, maxSupply, 1e12);
    }

    function testPublicCalculateQuadraticAmount_distributesMaxSupplyAcrossAllSlugsGivenLargeTotalSlugs()
        public
        view
    {
        uint maxSupply = 1e27;
        uint totalSlugs = 50;
        uint totalSum = 0;

        for (uint slugIndex = 0; slugIndex < totalSlugs; slugIndex++) {
            totalSum += sut.calculateQuadraticAmount(
                maxSupply, slugIndex, totalSlugs
            );
        }

        // Integer division truncation may cause sum to be slightly less than maxSupply
        assertApproxEqRel(totalSum, maxSupply, 1e12);
    }

    function testPublicCalculateQuadraticAmount_firstSlugGetsLargestAmount()
        public
        view
    {
        uint maxSupply = 1000e18;
        uint totalSlugs = 5;
        uint amount0 = sut.calculateQuadraticAmount(maxSupply, 0, totalSlugs);
        uint amount1 = sut.calculateQuadraticAmount(maxSupply, 1, totalSlugs);
        uint amountLast =
            sut.calculateQuadraticAmount(maxSupply, totalSlugs - 1, totalSlugs);

        assertTrue(amount0 > amount1);
        assertTrue(amount1 > amountLast);
        assertTrue(amountLast > 0);
    }
}
