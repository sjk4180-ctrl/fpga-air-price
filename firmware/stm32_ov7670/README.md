# OV7670 카메라 설정 펌웨어 (NUCLEO-F411RE)

전원이 켜지면 I2C(SCCB)로 OV7670 카메라의 레지스터를 한 번 설정합니다. 영상 데이터는 STM32를 거치지 않고 카메라에서 FPGA로 바로 들어갑니다.

## 설정 내용

| 항목 | 값 |
|---|---|
| 해상도 / 형식 | QVGA(320×240) / RGB565 |
| 자동 노출, 자동 게인, 자동 화이트밸런스 | 켬 |
| COM13 / COM16 | `0xC8` / `0x38` |
| 밝기 / 대비 / 채도 | 127 / `0x50` / 80 |

- I2C1 100 kHz, PB8(SCL), PB9(SDA)
- 설정이 끝나면 보드 LED(PA5)가 200 ms마다 바뀝니다. I2C 응답은 확인하지 않으므로, LED가 깜빡여도 카메라 설정이 성공했다는 뜻은 아닙니다.

## 빌드

1. STM32CubeIDE에서 NUCLEO-F411RE 프로젝트를 만들고 I2C1(PB8/PB9), HSE 클럭, PA5 출력을 설정합니다.
2. `Src/`, `Inc/`의 파일을 프로젝트의 `Core/Src`, `Core/Inc`에 넣고 빌드합니다. CubeMX 프로젝트 파일과 HAL 라이브러리는 포함하지 않았습니다.

## 출처와 라이선스

`OV7670.c`, `OV7670.h`, `OV7670_REG.h`는 J. Bajić의 [OptoLAB/OV7670-Camera-Demo](https://github.com/OptoLAB/OV7670-Camera-Demo)(GPL-3.0)를 수정한 코드입니다. 이 폴더에는 같은 [GPL-3.0](LICENSE)이 적용됩니다.

원본에서 바뀐 점 (2026.12):
- STM32F7 HAL → STM32F4 HAL
- DCMI/DMA 영상 캡처와 LPTIM 클럭 출력 제거 (영상은 FPGA가 받고, XCLK도 FPGA가 공급)
- 리셋 뒤 QVGA, RGB565를 바로 설정하고, 초기 레지스터 값(감마 곡선, 자동 노출 범위 등) 추가
