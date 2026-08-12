// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {RiskEngine} from "@vm/RiskEngine.sol";
import {Staging} from "@vm/Staging.sol";

/// The trader's staged plan (PRD §6.7):
///   A = Spend "MCD > 5 competitors", ~1w, LONG at 0.40   (momentum bet)
///   B = Poly  "MCD Q2 growth > X",   ~2w, LONG at 0.25   (fund with A's winnings)
///   win A -> recycle into B;  lose ANY leg -> call the whole thing off.
contract StagingTest is Test {
    function _plan() internal pure returns (RiskEngine.Leg[] memory stages) {
        stages = new RiskEngine.Leg[](2);
        stages[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 400_000); // A
        stages[1] = RiskEngine.Leg(1, RiskEngine.Side.LONG, 100, 250_000); // B
    }

    // §6.7 no-pre-credit: you lock only A's max-loss to begin, not A+B ($65).
    function test_startReserve_isFirstStageOnly_40() public pure {
        assertEq(Staging.startReserve(_plan()), int(40_000_000));
    }

    // Win A (non-final) -> stage B.
    function test_winFirst_opensNext() public pure {
        assertTrue(Staging.onResolve(0, 2, true) == Staging.Action.OPEN_NEXT);
    }

    // Win B (final) -> plan complete.
    function test_winLast_completes() public pure {
        assertTrue(Staging.onResolve(1, 2, true) == Staging.Action.COMPLETE);
    }

    // Lose A -> call the whole thing off (B never opens).
    function test_loseFirst_aborts() public pure {
        assertTrue(Staging.onResolve(0, 2, false) == Staging.Action.ABORT);
    }

    // Lose any leg, even the last -> abort (no further staging).
    function test_loseLast_aborts() public pure {
        assertTrue(Staging.onResolve(1, 2, false) == Staging.Action.ABORT);
    }

    // -------------------------------------------------------------------------
    // §6.5 buffer: requiredMargin = maxLoss + bps(price extremity, time-to-resolution)
    // -------------------------------------------------------------------------

    // Mid-priced leg (base 100bps), far from resolution (no time bucket) -> just the 1% base.
    function test_requiredMargin_midPrice_farFromResolution_baseBpsOnly()
        public
        pure
    {
        RiskEngine.Leg[] memory stages = new RiskEngine.Leg[](1);
        stages[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 400_000); // maxLoss $40

        uint nowTs = 1_000_000;
        uint margin = Staging.requiredMargin(stages, 0, nowTs + 30 days, nowTs);
        assertEq(margin, 40_400_000); // $40 * 1.01
    }

    // Same leg due within 1 day -> +200bps on top of the 100bps base = 300bps.
    function test_requiredMargin_dueWithinOneDay_addsTimeBps() public pure {
        RiskEngine.Leg[] memory stages = new RiskEngine.Leg[](1);
        stages[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 400_000); // maxLoss $40

        uint nowTs = 1_000_000;
        uint margin = Staging.requiredMargin(stages, 0, nowTs + 1 hours, nowTs);
        assertEq(margin, 41_200_000); // $40 * 1.03
    }

    // Near-certain price (<=0.05) -> +300bps instead of +100bps, even far from resolution.
    function test_requiredMargin_extremePrice_addsPriceBps() public pure {
        RiskEngine.Leg[] memory stages = new RiskEngine.Leg[](1);
        stages[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 20_000); // maxLoss $2, near-certain YES

        uint nowTs = 1_000_000;
        uint margin = Staging.requiredMargin(stages, 0, nowTs + 30 days, nowTs);
        assertEq(margin, 2_060_000); // $2 * 1.03
    }

    // Profit-only stage (maxLoss <= 0) needs no margin, buffer included. A LONG at price=0 can only
    // gain (YES) or break even (NO) — worst case is $0, so no buffer should be layered on top.
    function test_requiredMargin_profitOnlyStage_isZero() public pure {
        RiskEngine.Leg[] memory stages = new RiskEngine.Leg[](1);
        stages[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 0);

        uint nowTs = 1_000_000;
        assertEq(Staging.requiredMargin(stages, 0, nowTs + 1 hours, nowTs), 0);
    }
}
