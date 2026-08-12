// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {RiskEngine} from "@vm/RiskEngine.sol";

/// TDD spec for the risk engine. Two capabilities, both first-class:
///
///  1) Various / staggered legs (§6.2.4 / §6.7) — thematically related markets with
///     no hard constraint stay independent at open; cancel-on-loss / recycle-on-win
///     is staging policy after resolution, not an open-time margin discount.
///  2) Constraint-netted max-loss (§6.1 / §6.2) — XOR / PARTITION shrink joint loss
///     vs the sum of isolated legs.
///
/// Flagship book (trader intent):
///  - Spend (1w):  "McD sells more burgers than 5 competitors"     LONG at 0.40
///  - Poly  (2w):  "McD growth > X this quarter"                   LONG at 0.25
///  Thesis: McD has printed for ~2 months; bet it again on Spend, then roll
///  winnings into the quarter growth market. Lose either leg → call the book off.
///  Open-time max loss = both lose = $65 (staging does not discount this).
///
/// Constraint-netting check:
///  - McD Q2 partition shorts -> $9 netted (isolated $109)
contract RiskEngineTest is Test {
    function _leg(uint id, RiskEngine.Side side, uint size, uint price)
        internal
        pure
        returns (RiskEngine.Leg memory)
    {
        return RiskEngine.Leg(id, side, size, price);
    }

    function _set(uint n) internal pure returns (uint[] memory s) {
        s = new uint[](n);
        for (uint i; i < n; i++) {
            s[i] = i;
        }
    }

    // -------------------------------------------------------------------------
    // (1) Flagship: McD Spend (1w) → Poly growth (2w), staged / cancel-on-loss
    // -------------------------------------------------------------------------

    // Spend market ends ~1 week:  McD sells more burgers than five competitors.
    // Poly market ends ~2 weeks:  McD growth clears a quarter threshold.
    // Kinda related (same name / same tape), not XOR/PARTITION — independent default.
    //
    // Trader intent (§6.7):
    //   • open both as one book (or stage B contingent on A)
    //   • if Spend wins  → recycle collateral + PnL into the Poly growth leg
    //   • if either loses → call the whole thing off (auto-cancel remaining)
    //
    // Hard rule: that staging is post-resolution policy. At open, required margin
    // is still joint worst case = both lose = $40 + $25 = $65. Never pre-credit
    // hoped-for Spend winnings against the Poly leg.
    function test_independent_mcdStaggered_twoLongs_maxLoss_is65() public pure {
        RiskEngine.Leg[] memory legs = new RiskEngine.Leg[](2);
        legs[0] = _leg(0, RiskEngine.Side.LONG, 100, 400_000); // Spend burger share, 1w
        legs[1] = _leg(1, RiskEngine.Side.LONG, 100, 250_000); // Poly growth, 2w

        RiskEngine.Constraint[] memory none = new RiskEngine.Constraint[](0);

        assertEq(RiskEngine.maxLoss(legs, none), int(65_000_000));
    }

    // Same legs under a mistaken XOR would also land on $65 for two LONG Yes
    // (binding world is still "neither / both lose"). Constraint netting that
    // actually saves capital is covered by the partition shorts below — not by
    // inventing mutual exclusion between Spend burgers and quarter growth.
    function test_mcdStaggered_isNotXor_noOpenTimeDiscount() public pure {
        RiskEngine.Leg[] memory legs = new RiskEngine.Leg[](2);
        legs[0] = _leg(0, RiskEngine.Side.LONG, 100, 400_000);
        legs[1] = _leg(1, RiskEngine.Side.LONG, 100, 250_000);

        RiskEngine.Constraint[] memory none = new RiskEngine.Constraint[](0);
        RiskEngine.Constraint[] memory xor_ = new RiskEngine.Constraint[](1);
        xor_[0] = RiskEngine.Constraint(RiskEngine.Kind.XOR_WINNER, _set(2));

        // Related-but-not ⇒ must margin as independent. XOR would be wrong here;
        // for these two LONGs the number coincides, so we assert equality and
        // document that cancel-on-loss still must not shrink below this floor.
        assertEq(RiskEngine.maxLoss(legs, none), RiskEngine.maxLoss(legs, xor_));
        assertEq(RiskEngine.maxLoss(legs, none), int(65_000_000));
    }

    // -------------------------------------------------------------------------
    // (2) Constraint-netted max-loss (where XOR/PARTITION actually bites)
    // -------------------------------------------------------------------------

    // McD Q2: SHORT <1.5% at 0.56 + SHORT 1.5-2.5% at 0.35 over the 5-bracket PARTITION -> netted $9.
    function test_partition_twoShorts_mcd_maxLoss_is9() public pure {
        RiskEngine.Leg[] memory legs = new RiskEngine.Leg[](2);
        legs[0] = _leg(0, RiskEngine.Side.SHORT, 100, 560_000);
        legs[1] = _leg(1, RiskEngine.Side.SHORT, 100, 350_000);

        RiskEngine.Constraint[] memory cons = new RiskEngine.Constraint[](1);
        cons[0] = RiskEngine.Constraint(RiskEngine.Kind.PARTITION, _set(5));

        assertEq(RiskEngine.maxLoss(legs, cons), int(9_000_000));
    }

    // Savings thesis: the same two shorts margined in ISOLATION sum to $109 (vs $9 netted above).
    function test_partition_savings_vs_isolated() public pure {
        RiskEngine.Constraint[] memory none = new RiskEngine.Constraint[](0);

        RiskEngine.Leg[] memory a = new RiskEngine.Leg[](1);
        a[0] = _leg(0, RiskEngine.Side.SHORT, 100, 560_000);
        RiskEngine.Leg[] memory b = new RiskEngine.Leg[](1);
        b[0] = _leg(1, RiskEngine.Side.SHORT, 100, 350_000);

        int isolated =
            RiskEngine.maxLoss(a, none) + RiskEngine.maxLoss(b, none);
        assertEq(isolated, int(109_000_000));
    }
}
