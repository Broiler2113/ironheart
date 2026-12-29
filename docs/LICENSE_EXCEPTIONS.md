# Licence exceptions and notices

## The radio's voices (SAM), spec v2.6 2.1

The user asked for every voice in the game to be SAM's: the sound of
*Software Automatic Mouth*, a speech program of 1982 (Mark Barton, Don't Ask
Software). Its code never had an open licence, and the ports of it that are
public are translations of the original machine code whose standing is unclear.

What ships here is therefore **not** a port. `scripts/voice/sam_synth.gd` was
written from scratch for IRONHEART, without looking at SAM's code or at any
port, from the published method (three resonances summed for each pulse of the
voice, noise for the hisses, few levels) and from open research: Peterson and
Barney's vowel measurements (1952), Klatt's rules for consonants and durations
(1979, 1980), Sussman's locus equations (1991). It has SAM's four knobs (speed,
pitch, mouth, throat) with SAM's scales, so that settings mean the same.

- **Exception to the asset rules (v2.4):** no other generated audio may ship.
  The lines are marked `provenance: generated`, `exception: user-mandated SAM`
  in `assets/ASSET_MANIFEST.json`; `tools/asset_policy.py` accepts that mark for
  `assets/audio/voice/lines` only and leaves those files out of the caps.
- **Before any public or paid release:** have a person look at this again. The
  name SAM is used in the source and the documents to say what is imitated; it
  is not in the game.

## CMU Pronouncing Dictionary

`data/voice/lexicon.txt` holds the words the radio lines use, picked out of the
dictionary in `assets/_source/voice/cmudict.dict`. Its notice:

> Copyright (C) 1993-2015 Carnegie Mellon University. All rights reserved.
>
> Redistribution and use in source and binary forms, with or without
> modification, are permitted provided that the following conditions
> are met:
>
> 1. Redistributions of source code must retain the above copyright
>    notice, this list of conditions and the following disclaimer.
>    The contents of this file are deemed to be source code.
>
> 2. Redistributions in binary form must reproduce the above copyright
>    notice, this list of conditions and the following disclaimer in
>    the documentation and/or other materials provided with the
>    distribution.
>
> This work was supported in part by funding from the Defense Advanced
> Research Projects Agency, the Office of Naval Research and the National
> Science Foundation of the United States of America, and by member
> companies of the Carnegie Mellon Sphinx Speech Consortium. We acknowledge
> the contributions of many volunteers to the expansion and improvement of
> this dictionary.
>
> THIS SOFTWARE IS PROVIDED BY CARNEGIE MELLON UNIVERSITY ``AS IS'' AND
> ANY EXPRESSED OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
> THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
> PURPOSE ARE DISCLAIMED.  IN NO EVENT SHALL CARNEGIE MELLON UNIVERSITY
> NOR ITS EMPLOYEES BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
> SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
> LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
> DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
> THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
> (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
> OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
