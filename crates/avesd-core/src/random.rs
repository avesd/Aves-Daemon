/// A reproducible SplitMix64 stream for a single playback.
pub(crate) struct Random(u64);

impl Random {
    pub(crate) fn new(seed: u64) -> Self {
        Self(seed)
    }

    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }

    pub(crate) fn coin(&mut self) -> bool {
        self.next() & 1 != 0
    }

    pub(crate) fn range(&mut self, low: f64, high: f64) -> f64 {
        low + (high - low) * ((self.next() >> 11) as f64 / ((1u64 << 53) as f64))
    }

    /// Give each item the same probability. Rejection avoids modulo bias.
    pub(crate) fn choose<'a, T>(&mut self, items: &'a [T]) -> Option<&'a T> {
        if items.len() <= 1 {
            return items.first();
        }
        let count = items.len() as u64;
        let threshold = count.wrapping_neg() % count;
        loop {
            let value = self.next();
            if value >= threshold {
                return items.get((value % count) as usize);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Random;

    #[test]
    fn seeded_ranges_are_reproducible_and_half_open() {
        let (mut a, mut b) = (Random::new(17), Random::new(17));
        let values: Vec<_> = (0..8).map(|_| a.range(-2., 5.)).collect();
        assert_eq!(values, (0..8).map(|_| b.range(-2., 5.)).collect::<Vec<_>>());
        assert!(values.iter().all(|v| (-2.0..5.0).contains(v)));
        assert!(values.windows(2).any(|p| p[0] != p[1]));
        assert_ne!(values[0], Random::new(18).range(-2., 5.));
    }

    #[test]
    fn choice_handles_small_lists_and_rejects_the_biased_prefix() {
        // This seed emits zero first. For three items that value must be discarded.
        let mut random = Random::new(0u64.wrapping_sub(0x9e3779b97f4a7c15));
        assert_eq!(random.choose::<u8>(&[]), None);
        assert_eq!(random.choose(&[9]), Some(&9));
        let items = [11, 22, 33];
        for expected in [22, 11, 22, 22, 22, 11, 33, 33] {
            assert_eq!(random.choose(&items), Some(&expected));
        }
    }
}
