# InkVoice notices

InkVoice's own code is under the MIT License (see LICENSE).

## Third-party notices

The app bundle carries the components below. Licence texts for whisper.cpp, ggml and
libomp are included next to this file as `LICENSE-*.txt`.

## Parakeet TDT 0.6B v2 speech model

- Author: NVIDIA. Model: https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2
- Licence: Creative Commons Attribution 4.0 International (CC BY 4.0),
  https://creativecommons.org/licenses/by/4.0/legalcode.en
- Changes: the model was converted to ggml format and quantized to 8 bits
  (Q8_0) by JoaoZaokk, https://huggingface.co/JoaoZaokk/parakeet-tdt-0.6b-v2-ggml
  (file `ggml-parakeet-tdt-0.6b-v2-q8_0.bin`).
- NVIDIA does not endorse InkVoice.

## Silero VAD voice-activity model

- Author: Silero Team, https://github.com/snakers4/silero-vad
- Converted to ggml format by ggml-org, https://huggingface.co/ggml-org/whisper-vad
  (file `ggml-silero-v6.2.0.bin`).
- Licence: MIT License.

    MIT License

    Copyright (c) 2020-present Silero Team

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
## Speech runtime

- whisper.cpp and ggml: MIT License, Copyright (c) The ggml authors.
- LLVM OpenMP runtime (libomp): Apache License 2.0 with LLVM Exceptions.

## Software updates

Update-enabled releases include Sparkle 2.11.1 from
https://github.com/sparkle-project/Sparkle and its license and third-party
notices in Resources/LICENSE-Sparkle.txt.
