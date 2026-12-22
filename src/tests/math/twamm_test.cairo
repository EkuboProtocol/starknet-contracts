use crate::math::ticks::constants::MAX_TICK_SPACING;
use crate::math::ticks::tick_to_sqrt_ratio;
use crate::math::time::to_duration;
use crate::math::twamm::{
    calculate_amount_from_sale_rate, calculate_c, calculate_next_sqrt_ratio,
    calculate_reward_amount, calculate_sale_rate, constants,
};
use crate::types::bounds::max_bounds;
use crate::types::i129::i129;


const SIXTEEN_POW_ZERO: u64 = 0x1;
const SIXTEEN_POW_ONE: u64 = 0x10;
const SIXTEEN_POW_TWO: u64 = 0x100;
const SIXTEEN_POW_THREE: u64 = 0x1000;
const SIXTEEN_POW_FOUR: u64 = 0x10000;
const SIXTEEN_POW_FIVE: u64 = 0x100000;
const SIXTEEN_POW_SIX: u64 = 0x1000000;
const SIXTEEN_POW_SEVEN: u64 = 0x10000000;
const SIXTEEN_POW_EIGHT: u64 = 0x100000000; // 2**32

#[test]
#[fuzzer]
fn fuzz_calculate_sale_rate_matches_fixed_point_division(amount_seed: u64, duration_seed: u32) {
    let amount: u128 = amount_seed.into();
    let duration = if duration_seed == 0 {
        1
    } else {
        duration_seed
    };
    let expected: u128 = ((amount.into() * constants::X32_u256) / duration.into())
        .try_into()
        .unwrap();

    assert_eq!(calculate_sale_rate(amount, duration), expected);
}

#[test]
#[fuzzer]
fn fuzz_amount_from_sale_rate_rounding(sale_rate_seed: u64, duration: u32) {
    let sale_rate: u128 = sale_rate_seed.into();
    let down = calculate_amount_from_sale_rate(sale_rate, duration, false);
    let up = calculate_amount_from_sale_rate(sale_rate, duration, true);

    assert(down <= up, 'rounding order');
    assert(up - down <= 1, 'rounding error');
    assert(down * constants::X32_u128 <= sale_rate * duration.into(), 'floor lower bound');
}

#[test]
#[fuzzer]
fn fuzz_calculate_c_is_bounded_and_symmetric(
    sqrt_ratio_a_seed: u128, sqrt_ratio_b_seed: u128, round_up: bool,
) {
    let sqrt_ratio_a: u256 = sqrt_ratio_a_seed.into();
    let sqrt_ratio_b: u256 = sqrt_ratio_b_seed.into();
    let (c_ab, sign_ab) = calculate_c(sqrt_ratio_a, sqrt_ratio_b, round_up);
    let (c_ba, sign_ba) = calculate_c(sqrt_ratio_b, sqrt_ratio_a, round_up);

    assert(c_ab <= constants::X128, 'c bounded');
    assert_eq!(c_ab, c_ba);
    if sqrt_ratio_a != sqrt_ratio_b {
        assert_eq!(sign_ab, !sign_ba);
    }
}

#[test]
#[fuzzer]
fn fuzz_next_sqrt_ratio_stays_between_price_and_sale_ratio(
    sqrt_ratio_seed: u256,
    liquidity_seed: u64,
    token0_seed: u64,
    token1_seed: u64,
    time_elapsed: u16,
    fee: u128,
) {
    let sqrt_ratio = crate::math::ticks::min_sqrt_ratio()
        + (sqrt_ratio_seed % (crate::math::ticks::max_sqrt_ratio()
            - crate::math::ticks::min_sqrt_ratio()));
    let token0_sale_rate: u128 = token0_seed.into() + 1;
    let token1_sale_rate: u128 = token1_seed.into() + 1;
    let sqrt_sale_ratio = calculate_next_sqrt_ratio(
        sqrt_ratio, 0, token0_sale_rate, token1_sale_rate, 0, fee,
    );
    let next = calculate_next_sqrt_ratio(
        sqrt_ratio,
        liquidity_seed.into(),
        token0_sale_rate,
        token1_sale_rate,
        time_elapsed.into(),
        fee,
    );

    if sqrt_sale_ratio >= sqrt_ratio {
        assert(next >= sqrt_ratio, 'moves up from price');
        assert(next <= sqrt_sale_ratio, 'moves towards sale ratio');
    } else {
        assert(next <= sqrt_ratio, 'moves down from price');
        assert(next >= sqrt_sale_ratio, 'moves towards sale ratio');
    }
}


mod SaleRateTest {
    use super::{
        SIXTEEN_POW_EIGHT, SIXTEEN_POW_FIVE, SIXTEEN_POW_FOUR, SIXTEEN_POW_ONE, SIXTEEN_POW_SEVEN,
        SIXTEEN_POW_SIX, SIXTEEN_POW_THREE, SIXTEEN_POW_TWO, calculate_amount_from_sale_rate,
        calculate_sale_rate, constants, to_duration,
    };

    #[test]
    fn test_sale_rates_smallest_amount() {
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_ONE)),
            0x10000000,
        );
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_TWO)),
            0x1000000,
        );
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_THREE)),
            0x100000,
        );
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_FOUR)),
            0x10000,
        );
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_FIVE)),
            0x1000,
        );
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_SIX)),
            0x100,
        );
        assert_eq!(
            calculate_sale_rate(amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_SEVEN)),
            0x10,
        );
        assert_eq!(
            calculate_sale_rate(
                amount: 1, duration: to_duration(start: 0, end: SIXTEEN_POW_EIGHT - 1),
            ),
            0x1,
        );
    }

    #[test]
    #[should_panic(expected: ('SALE_RATE_OVERFLOW',))]
    fn test_sale_rates_overflow() {
        calculate_sale_rate(amount: 0xffffffffffffffffffffffffffffffff, duration: 0xffffffff);
    }

    #[test]
    fn test_calculate_amount_from_sale_rate() {
        assert_eq!(calculate_amount_from_sale_rate(0, 100, false), 0);
        assert_eq!(calculate_amount_from_sale_rate(1 * constants::X32_u128, 100, false), 100);
        assert_eq!(calculate_amount_from_sale_rate(2 * constants::X32_u128, 100, false), 200);

        assert_eq!(calculate_amount_from_sale_rate(0, 100, true), 0);
        assert_eq!(calculate_amount_from_sale_rate(1 * constants::X32_u128, 100, true), 100);
        assert_eq!(calculate_amount_from_sale_rate(2 * constants::X32_u128, 100, true), 200);

        // 0.5 sale rate
        assert_eq!(calculate_amount_from_sale_rate(2147483648, 3, false), 1);
        assert_eq!(calculate_amount_from_sale_rate(2147483648, 3, true), 2);
    }

    #[test]
    fn test_place_order_sale_rate() {
        run_place_order_and_validate_sale_rate(
            amount: 100_000_000,
            start_time: 0,
            end_time: SIXTEEN_POW_ONE,
            expected_sale_rate: 0x5f5e1000000000 // 6,250,000 * 2**32
        );
        run_place_order_and_validate_sale_rate(
            amount: 100_000_000,
            start_time: 0,
            end_time: SIXTEEN_POW_TWO,
            expected_sale_rate: 0x5f5e100000000 // ~ 390,625 * 2**32
        );
        run_place_order_and_validate_sale_rate(
            amount: 100_000_000,
            start_time: 0,
            end_time: SIXTEEN_POW_THREE,
            // scaled by 2**32
            expected_sale_rate: 0x5f5e10000000 // ~ 24,414.0625 * 2**32
        );
        run_place_order_and_validate_sale_rate(
            amount: 100_000_000,
            start_time: 0,
            end_time: SIXTEEN_POW_FOUR,
            // scaled by 2**32
            expected_sale_rate: 0x5f5e1000000 // ~ 1,525.87890625 * 2**32
        );
        run_place_order_and_validate_sale_rate(
            amount: 100_000_000,
            start_time: 0,
            end_time: SIXTEEN_POW_FIVE,
            // scaled by 2**32
            expected_sale_rate: 0x5f5e100000 // ~ 95.3674316406 * 2**32
        );
        run_place_order_and_validate_sale_rate(
            amount: 100_000_000,
            start_time: 0,
            end_time: SIXTEEN_POW_SIX,
            // scaled by 2**32
            expected_sale_rate: 0x5f5e10000 // ~ 5.9604644775 * 2**32
        );
    }

    fn run_place_order_and_validate_sale_rate(
        amount: u128, start_time: u64, end_time: u64, expected_sale_rate: u128,
    ) {
        assert_eq!(
            calculate_sale_rate(amount, duration: to_duration(start: start_time, end: end_time)),
            expected_sale_rate,
        );
    }
}

mod RewardRateTest {
    use super::{SIXTEEN_POW_EIGHT, calculate_reward_amount};

    #[test]
    fn test_largest_reward_amount_no_overflow() {
        // 2**256 - 2**128
        let reward_rate = 0xffffffffffffffffffffffffffffffff000000000000000000000000;
        // only way to get largest reward amount is with the smallest sale rate
        let sale_rate = SIXTEEN_POW_EIGHT.into();
        // 2**128 - 1
        let expected_amount = 0xffffffffffffffffffffffffffffffff;

        let amount = calculate_reward_amount(reward_rate: reward_rate, sale_rate: sale_rate);

        assert_eq!(expected_amount, amount);
    }
}

mod TWAMMMathTest {
    use crate::math::delta::{amount0_delta, amount1_delta};
    use crate::math::muldiv::muldiv;
    use super::{calculate_c, calculate_next_sqrt_ratio, constants};


    fn assert_case_c(sqrt_ratio: u256, sqrt_sell_ratio: u256, expected: (u256, bool)) {
        let (val, sign) = calculate_c(sqrt_ratio, sqrt_sell_ratio, false);
        let (expected_val, expected_sign) = expected;

        assert_eq!(val, expected_val);
        assert_eq!(sign, expected_sign);
    }

    #[test]
    fn test_zero_c() {
        assert_case_c(sqrt_ratio: 0, sqrt_sell_ratio: 0, expected: (0, false));
        assert_case_c(sqrt_ratio: 1, sqrt_sell_ratio: 1, expected: (0, false));
        assert_case_c(sqrt_ratio: 0, sqrt_sell_ratio: 1, expected: (constants::X128, false));
    }

    #[test]
    fn test_c_min_values() {
        assert_case_c(sqrt_ratio: 0, sqrt_sell_ratio: 0, expected: (0, false));
        assert_case_c(
            sqrt_ratio: 0, sqrt_sell_ratio: 1, expected: (u256 { low: 0, high: 0x1 }, false),
        );
        assert_case_c(
            sqrt_ratio: 1, sqrt_sell_ratio: 0, expected: (u256 { low: 0, high: 0x1 }, true),
        );
        assert_case_c(sqrt_ratio: 1, sqrt_sell_ratio: 1, expected: (0, false));
    }

    #[test]
    fn test_production_issue() {
        let sqrt_ratio = 286363514177267035440548892163466107483369185;
        let liquidity = 130385243018985227;
        let token0_sale_rate = 1917585044284;
        let token1_sale_rate = 893194653345642013054241177;
        let fee = 0xccccccccccccccccccccccccccccccc;
        let time_elapsed = 360;
        let two_pow_32 = 0x100000000;

        let sqrt_ratio_next = calculate_next_sqrt_ratio(
            sqrt_ratio: sqrt_ratio,
            liquidity: liquidity,
            token0_sale_rate: token0_sale_rate,
            token1_sale_rate: token1_sale_rate,
            time_elapsed: time_elapsed,
            fee: fee,
        );
        assert_eq!(sqrt_ratio_next, 286548851173862825560992588551104808498771331);

        let token0_sold_amount = muldiv(
            token0_sale_rate.into(), time_elapsed.into(), two_pow_32, false,
        )
            .unwrap();
        let token1_sold_amount = muldiv(
            token1_sale_rate.into(), time_elapsed.into(), two_pow_32, false,
        )
            .unwrap();

        assert_eq!(
            (
                token0_sold_amount,
                token1_sold_amount,
                amount0_delta(sqrt_ratio_next, sqrt_ratio, liquidity, false).into(),
                amount1_delta(sqrt_ratio_next, sqrt_ratio, liquidity, false).into(),
            ),
            // 0.16073 USDC for 74866710976797883561 - (71015167668577728143/0.95) =
            // 0.113902904610801 EKUBO price ~= 1.411114146291565 USDC/EKUBO
            // other side gets 100371327 USDC for 74866710976797883561 EKUBO, for a price of
            // approximately 1.3406669759
            (160730, 74866710976797883561, 100210597, 71015167668577728143),
        );
    }

    #[test]
    fn test_c_max_values() {
        // max sqrt ratio is 2**192
        let max_sqrt_ratio = 0x1000000000000000000000000000000000000000000000000_u256;
        // max sqrt sell ratio is 2**128
        let max_sqrt_sell_ratio = 0xffffffffffffffffffffffffffffffff_u256;

        assert_case_c(
            sqrt_ratio: max_sqrt_ratio,
            sqrt_sell_ratio: max_sqrt_sell_ratio,
            expected: (u256 { low: 0xfffffffffffffffe0000000000000001, high: 0 }, true),
        );
    }

    #[test]
    fn test_c_range() {
        // positive
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 15,
            expected: (u256 { low: 0x33333333333333333333333333333333, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 20,
            expected: (u256 { low: 0x55555555555555555555555555555555, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 30,
            expected: (u256 { low: 0x80000000000000000000000000000000, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 40,
            expected: (u256 { low: 0x99999999999999999999999999999999, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 50,
            expected: (u256 { low: 0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 60,
            expected: (u256 { low: 0xb6db6db6db6db6db6db6db6db6db6db6, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 90,
            expected: (u256 { low: 0xcccccccccccccccccccccccccccccccc, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 150,
            expected: (u256 { low: 0xe0000000000000000000000000000000, high: 0 }, false),
        );
        assert_case_c(
            sqrt_ratio: 10,
            sqrt_sell_ratio: 190,
            expected: (u256 { low: 0xe6666666666666666666666666666666, high: 0 }, false),
        );
        // negative
        assert_case_c(
            sqrt_ratio: 15,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0x33333333333333333333333333333333, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 20,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0x55555555555555555555555555555555, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 30,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0x80000000000000000000000000000000, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 40,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0x99999999999999999999999999999999, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 50,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 60,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0xb6db6db6db6db6db6db6db6db6db6db6, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 90,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0xcccccccccccccccccccccccccccccccc, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 150,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0xe0000000000000000000000000000000, high: 0 }, true),
        );
        assert_case_c(
            sqrt_ratio: 190,
            sqrt_sell_ratio: 10,
            expected: (u256 { low: 0xe6666666666666666666666666666666, high: 0 }, true),
        );
    }

    #[test]
    fn test_calculate_next_sqrt_ratio() {
        // token0_sale_rate and token1_sale_rate are always non-zero.
        // liquidity is zero, price is sqrt_sale_ratio
        let next_sqrt_ratio = calculate_next_sqrt_ratio(
            sqrt_ratio: 0x0,
            liquidity: 0x0,
            token0_sale_rate: constants::X32_u128,
            token1_sale_rate: constants::X32_u128,
            time_elapsed: 1,
            fee: 0,
        );
        // sqrt_ratio = 1
        assert_eq!(next_sqrt_ratio, constants::X128);

        // c is zero since sqrt_ratio == sqrt_sale_ratio, price is sqrt_sale_ratio
        let next_sqrt_ratio = calculate_next_sqrt_ratio(
            sqrt_ratio: constants::X128,
            liquidity: constants::X64_u128,
            token0_sale_rate: constants::X32_u128,
            token1_sale_rate: constants::X32_u128,
            time_elapsed: 1,
            fee: 0,
        );
        // sqrt_ratio = 1
        assert_eq!(next_sqrt_ratio, constants::X128);

        let next_sqrt_ratio = calculate_next_sqrt_ratio(
            sqrt_ratio: constants::X128,
            liquidity: 10_000 * 1000000000000000000,
            token0_sale_rate: 5000 * constants::X32_u128,
            token1_sale_rate: 500 * constants::X32_u128,
            time_elapsed: 1,
            fee: 0,
        );
        // sqrt_ratio ~= .99
        assert_eq!(next_sqrt_ratio, 340282366920938463310247542317352567102);

        // very low liquidity
        let next_sqrt_ratio = calculate_next_sqrt_ratio(
            sqrt_ratio: constants::X128,
            liquidity: 10,
            token0_sale_rate: 5000 * constants::X32_u128,
            token1_sale_rate: 500 * constants::X32_u128,
            time_elapsed: 1,
            fee: 0,
        );
        // sqrt_ratio will be sqrt_sale_ratio
        assert_eq!(next_sqrt_ratio, 107606732706330320687810575726449262521);
    }

    // Sells amount0 and amount1 at a price of 1, and returns the amounts that the pool receives
    fn swapped_amounts(liquidity: u128, amount0: u128, amount1: u128) -> (u128, u128) {
        let next_sqrt_ratio = calculate_next_sqrt_ratio(
            sqrt_ratio: constants::X128,
            :liquidity,
            token0_sale_rate: amount0 * constants::X32_u128,
            token1_sale_rate: amount1 * constants::X32_u128,
            time_elapsed: 1,
            fee: 0,
        );
        if next_sqrt_ratio >= constants::X128 {
            (0, amount1_delta(next_sqrt_ratio, constants::X128, liquidity, false))
        } else {
            (amount0_delta(next_sqrt_ratio, constants::X128, liquidity, false), 0)
        }
    }

    // |actual - expected| <= expected / 10**6 + 1
    fn assert_close(actual: u128, expected: u128) {
        let diff = if actual > expected {
            actual - expected
        } else {
            expected - actual
        };
        assert(diff <= expected / 1000000 + 1, 'not close');
    }

    // The exponent is less than 1 unit of 2**-64 in the first case, which used to be truncated to 0
    // when the price increases. The price did not move at all, and the whole token1 amount went to
    // the token0 sellers.
    #[test]
    fn test_small_exponent_price_increases() {
        let liquidity: u128 = 10000000000000000000000000; // 1e25
        for amount1 in array![70000000000_u128, 270000000000, 100000000000000].span() {
            let (swapped0, swapped1) = swapped_amounts(liquidity, 1, *amount1);
            assert(swapped0 == 0, 'token0 is not swapped');
            assert_close(swapped1, *amount1);
        }
    }

    // The exponent used to be rounded up when the price decreases, away from the current price
    #[test]
    fn test_small_exponent_price_decreases() {
        let liquidity: u128 = 10000000000000000000000000; // 1e25
        for amount0 in array![70000000000_u128, 270000000000, 100000000000000].span() {
            let (swapped0, swapped1) = swapped_amounts(liquidity, *amount0, 1);
            assert(swapped1 == 0, 'token1 is not swapped');
            assert_close(swapped0, *amount0);

            // half of the amount is matched with the other side
            let (swapped0, _) = swapped_amounts(liquidity, *amount0, *amount0 / 2);
            assert_close(swapped0, *amount0 / 2);
        }
    }

    // The two ways to compute e**x agree where one takes over from the other
    #[test]
    fn test_small_exponent_limit_is_continuous() {
        // the exponent is amount * 2**65 / liquidity, or 2**32 at this liquidity
        let amount: u128 = 100000000000000000; // 1e17
        let liquidity = amount * 0x200000000;
        for l in array![liquidity / 1000000 * 999999, liquidity / 1000000 * 1000001].span() {
            let (_, swapped1) = swapped_amounts(*l, amount, amount);
            assert(swapped1 == 0, 'balanced');
            let (_, swapped1) = swapped_amounts(*l, amount / 2, amount * 2);
            assert_close(swapped1, amount * 2 - amount / 2);
        }
    }
}

mod MaxPrices {
    use super::{MAX_TICK_SPACING, constants, i129, max_bounds, tick_to_sqrt_ratio};

    #[test]
    fn test_max_min_tick() {
        let bounds = max_bounds(MAX_TICK_SPACING);
        assert_eq!(bounds.lower, i129 { mag: constants::MAX_USABLE_TICK_MAGNITUDE, sign: true });
        assert_eq!(bounds.upper, i129 { mag: constants::MAX_USABLE_TICK_MAGNITUDE, sign: false });
    }

    #[test]
    fn test_max_min_sqrt_ratio() {
        let bounds = max_bounds(MAX_TICK_SPACING);
        let (min_sqrt_ratio, max_sqrt_ratio) = (
            tick_to_sqrt_ratio(bounds.lower), tick_to_sqrt_ratio(bounds.upper),
        );

        assert_eq!(min_sqrt_ratio, constants::MAX_BOUNDS_MIN_SQRT_RATIO);
        assert_eq!(max_sqrt_ratio, constants::MAX_BOUNDS_MAX_SQRT_RATIO);
    }
}
