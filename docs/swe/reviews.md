+++
document = "SW-REVIEWS"
revision = "A"
+++

# Software at the milestone reviews

What Skein brings to its reviews: the maturity of each product (the handbook's topic 7.08) and the criteria of each review (topic 7.09), which Skein provides read-only, in `standards/npr7150.2d/`.

## The reviews, tailored

Skein is developed in increments, and is part of no program with life-cycle reviews and key decision points. Its milestone (%[SWE-037]) is the release, and the review of each is the pull request from `dev` to `main`: emanspeaks reviews what it holds, with its CI run, and merging it releases it. The handbook's criteria are held to as they bear on that one review: the requirements are traced and tested (topic 7.09's numeric gates on requirements volatility and on what is still to be decided are met trivially, since no requirement is ever to be decided and each changes only with its behavior); waivers and deviations are recorded in the [Requirements Mapping Matrix](rmm.md) before the release. The `[maturity] milestone` of `.skein/config.toml` is left unset, so `skein check` holds no document to one review's maturity.

## Maturity of the products

The maturity the handbook expects of each product at each review; Skein's documents are all baselined (`maturity = "B"`) and updated with each release that changes them.

```skein
list product columns=mcr,srr,sw_rr,mdr,sdr,pdr,cdr,sir,trr,sar,orr
```
