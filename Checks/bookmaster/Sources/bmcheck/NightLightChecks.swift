import Foundation

/// Night Light (`NightLight`): the soft tint's strength and the dimmer's, the words the sliders say, and where it
/// starts when the reader turns it on.
func nightLightChecks() {
    section("Night Light")
    check("its tint is soft — at most 0.3 of the page",
          NightLight.tint(warmth: 1) == NightLight.stain
              && NightLight.stain > 0 && NightLight.stain <= 0.3)
    check("no warmth is no tint, and half warmth half a tint",
          NightLight.tint(warmth: 0) == 0
              && abs(NightLight.tint(warmth: 0.5) - NightLight.stain / 2) < 1e-9)
    check("a warmth past its ends is held to them, and a number that is none is no tint",
          NightLight.tint(warmth: 2) == NightLight.stain && NightLight.tint(warmth: -1) == 0
              && NightLight.tint(warmth: .nan) == 0 && NightLight.tint(warmth: .infinity) == 0)

    check("the dimmer lowers the page by at most 0.6",
          NightLight.maxDim == 0.6 && NightLight.shade(dim: 0.6) == 0.6 && NightLight.shade(dim: 1) == 0.6)
    check("the dimmer is what it is set to, and nothing less than nothing",
          NightLight.shade(dim: 0.25) == 0.25 && NightLight.shade(dim: -0.2) == 0
              && NightLight.shade(dim: .nan) == 0 && NightLight.shade(dim: .infinity) == 0)

    check("nothing set draws nothing; either one draws something",
          !NightLight.draws(warmth: 0, dim: 0) && NightLight.draws(warmth: 0.5, dim: 0)
              && NightLight.draws(warmth: 0, dim: 0.2))

    check("the slider says how warm it is as it moves",
          NightLight.warmthLabel(0.6) == "60% warm" && NightLight.warmthLabel(0) == "0% warm"
              && NightLight.warmthLabel(1) == "100% warm" && NightLight.warmthLabel(.nan) == "0% warm",
          NightLight.warmthLabel(0.6))
    check("the dimmer says how lowered it is",
          NightLight.dimLabel(0) == "0%" && NightLight.dimLabel(NightLight.maxDim) == "100%"
              && NightLight.dimLabel(0.3) == "50%",
          NightLight.dimLabel(0.3))

    check("turned on with nothing set, it starts warm and lowered",
          NightLight.startingWarmth(0) == NightLight.startWarmth
              && NightLight.startingDim(0) == NightLight.startDim
              && NightLight.startWarmth > 0 && NightLight.startDim > 0)
    check("…and keeps what the reader set",
          NightLight.startingWarmth(0.8) == 0.8 && NightLight.startingDim(0.1) == 0.1
              && NightLight.startingWarmth(.nan) == NightLight.startWarmth)
}
