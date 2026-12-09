# 리눅스 서버 운영 및 관제 자동화 미션 학습·진행 가이드

> **학습 원칙**: 정답 명령어·코드를 그대로 복붙하지 않고, **핵심 개념 이해 → 힌트 기반 직접 구현 → 결과 검증 및 증거 수집** 순서로 진행합니다.
> **개념 참고서**: 각 단계의 상세 원리와 실무 함정은 [`docs/concepts.md`](./concepts.md)에 정리되어 있습니다.
> **최종 수행 내역서**: 평가·제출용 문서는 [`README.md`](../README.md)에 정리되어 있습니다.

## 1. 미션 개요 및 최종 목표

서버 장애 발생 시 '감'이 아니라 **데이터(로그)**로 원인을 추적할 수 있도록, 다중 사용자 권한 분리·네트워크 보안·애플리케이션 배포 환경·Bash 관제 자동화(`monitor.sh`)·주기 실행(`cron`)까지 서버 운영 환경 전반을 직접 구축합니다.

### 완료 후 스스로 설명할 수 있어야 하는 6가지
- [x] SSH 포트 변경(20022)과 Root 원격 로그인 차단이 왜 기본 보안인지
- [x] 방화벽(UFW 또는 firewalld)으로 "필요 포트만 허용(화이트리스트)" 정책을 구성·검증하는 방법
- [x] 역할 기반 계정/그룹과 ACL로 공유 디렉토리와 보안 디렉토리를 분리하는 이유
- [x] 환경 변수(`AGENT_HOME` 등)로 실행 환경을 고정하는 이유와 검증 방법
- [x] Bash 스크립트로 프로세스·포트·리소스를 수집해 로그로 남기고 문제를 추적하는 흐름
- [x] `crontab` 주기 실행 방법과 로그 보존 정책(순환·압축·삭제)이 필요한 이유

## 2. 최종 제출 산출물 및 증거 자료 체크리스트

제출물 2가지: **(1) 요구사항 수행 내역서(`README.md`)**, **(2) `monitor.sh` 소스코드**

### 필수 증거 자료 8가지
- [x] 1. SSH 포트 변경(`20022`) 및 Root 원격 접속 차단 설정 확인 내역 (`sshd -T`, `ss -tulpn`)
- [x] 2. 방화벽(UFW/firewalld) 활성화 및 `20022/tcp`, `15034/tcp`만 허용 내역 (`ufw status`)
- [x] 3. 계정(`agent-admin`, `agent-dev`, `agent-test`) / 그룹(`agent-common`, `agent-core`) 생성 확인 내역 (`/etc/group`, `id`, `/etc/passwd`)
- [x] 4. 디렉토리 구조 및 권한(ACL 포함) 확인 내역 (`ls -ld`, `getfacl`, `agent-test` 접근 테스트)
- [x] 5. 앱 Boot Sequence 5단계 `[OK]` 및 `Agent READY` 출력 확인 내역 (5단계 `[OK]`, `0.0.0.0:15034` LISTEN, `ps aux`)
- [x] 6. `monitor.sh` 실행 결과(프로세스/포트/방화벽/리소스/경고) 내역
- [x] 7. `/var/log/agent-app/monitor.log` 누적 기록 확인(최근 라인) 내역
- [x] 8. `crontab` 매분 실행 등록 및 자동 실행 확인(1분 후 로그 증가) 내역

## 3. 실습 환경 준비 (Ubuntu 22.04 Docker)

- **현재 상태**: Ubuntu 22.04 Docker 컨테이너(`ubuntu-port-test`) 실행 및 필수 패키지 설치 완료
- **컨테이너 실행 시 핵심 옵션**
  - 백그라운드 유지: `-dit` (PID 1 프로세스 종료 방지)
  - 방화벽(`ufw`) 커널 권한: `--cap-add=NET_ADMIN`
  - 포트 포워딩: `-p 20022:20022 -p 15034:15034`
  - 작업 폴더 마운트: `-v "$(pwd)":/workspace`
- **컨테이너 내부 사전 준비**
  - `apt update` 후 설치: `openssh-server`, `ufw`, `iproute2`(`ss`), `sudo`, `acl`(`getfacl`/`setfacl`), `cron`, `procps`, `nano`, `unzip`
  - Docker 컨테이너는 `systemd`가 없으므로 서비스 제어 시 `systemctl` 대신 `service <이름> start|restart|status` 사용

## 4. 단계별 학습 로드맵 및 현황

### 1단계: 기본 보안 및 네트워크 설정 (완료)
- [x] SSH 포트 `20022` 변경 및 `PermitRootLogin no` 적용 (`sshd -t`, `service ssh restart`, `ss -tulpn`, `sshd -T` 검증)
- [x] 방화벽(`ufw`) 활성화 및 `20022/tcp`, `15034/tcp`만 허용 (`ufw status` 검증)

### 2단계: 계정 · 그룹 · 권한 체계 (완료)
- [x] 계정 3개(`agent-admin`, `agent-dev`, `agent-test`) · 그룹 2개(`agent-common`, `agent-core`) 생성 및 기본 쉘 `/bin/bash` 통일
- [x] 디렉토리 4개 생성 및 권한(`2770` SetGID, 상위 폴더 `750`) / ACL(`setfacl`/`getfacl`) 적용 및 `agent-test` 격리 테스트 완료

### 3단계: 애플리케이션 실행 환경 구성 (완료)
- [x] `agent-admin` 환경 변수 5개(`~/.bashrc`) 등록 (`AGENT_KEY_PATH=$AGENT_HOME/api_keys`)
- [x] 키 파일(`$AGENT_HOME/api_keys/secret.key`) 생성 및 `agent-app-linux-arm64` 일반 계정 실행(`Agent READY`, `0.0.0.0:15034` LISTEN) 확인

### 4단계: 시스템 관제 자동화 스크립트 (`monitor.sh`) (완료)
- [x] 파일 정책 적용: `/home/agent-admin/agent-app/bin/monitor.sh` (`chown agent-dev:agent-core`, `chmod 750`)
- [x] Health Check (`pgrep -f -n`, `ss -tln | grep -q`, 실패 시 `exit 1`)
- [x] 방화벽 점검 (`/etc/sudoers.d/agent-admin` 최소 권한 `NOPASSWD`, 비활성 시 `[WARNING]` 출력)
- [x] 리소스 수집 & 임계값 경고 (`top -bn2 -d 0.2` + `gsub(/,/, " ")`, `free`, `df -P /`, `awk` 소수점 비교)
- [x] 로그 순환(10MB/10개 거꾸로 `for`문), `DISK_USED:` 포맷 이어쓰기(`>>`), 상단 `export PATH` 추가

### 5단계: 자동 실행 (`cron`) 설정 및 검증 (완료)
- [x] `root`에서 `service cron start`로 `cron` 데몬 기동
- [x] `agent-admin` `crontab -e`에 `* * * * * /home/agent-admin/agent-app/bin/monitor.sh >/dev/null 2>&1` 등록 및 `crontab -l` 확인
- [x] `tail -n 10 /var/log/agent-app/monitor.log`로 `22:34:01` → `22:35:02` → `22:36:01` 매분 자동 누적 확인

### 보너스 과제 (선택)
- [ ] **보너스 1 (`report.sh`)**: `monitor.log` 분석(CPU/MEM/DISK 평균·최대·최소·샘플 수, 시간 구간 필터)
- [ ] **보너스 2 (시간 기반 로그 보존)**: 7일 경과 `*.log` 압축 → `/var/log/monitor/agent-app/archive/` 이동 → 30일 경과 `*.gz` 삭제 + 예외 처리

## 5. 트러블슈팅 기록 (Troubleshooting Log)

| 단계 | 발생 이슈 / 에러 | 원인 | 해결 방법 |
| :--- | :--- | :--- | :--- |
| 준비 | macOS 로컬 `/etc/ssh/`에서 작업할 뻔함 | Docker 진입 전 호스트 터미널에서 실행 | `uname -a`로 OS 확인 후 Ubuntu 22.04 Docker 컨테이너로 분리 |
| 준비 | `docker run -d` 실행 직후 컨테이너 종료 | PID 1(`/bin/bash`)에 터미널 입력이 없어 즉시 종료 | `-dit` + `--cap-add=NET_ADMIN` + 포트/볼륨 옵션으로 재실행 |
| 1단계 | `sshd -t` 실행 시 `/run/sshd` 누락 에러 | 컨테이너에서 SSH를 한 번도 띄우지 않아 권한 분리 폴더 미생성 | `service ssh start` 또는 `mkdir -p /run/sshd` 후 `sshd -t` 통과 |
| 2단계 | `su - agent-test` 시 홈 없음 경고 및 `$` 쉘 | `useradd` 시 `-m`, `-s /bin/bash` 미지정 | `usermod -s /bin/bash`로 3개 계정 쉘 통일 |
| 2단계 | `upload-files` 하이픈 오타 및 상위 폴더 `777 root:root` | 폴더명 오타 및 초기 생성 권한 과다 오픈 | `mv`로 `upload_files` 수정, 상위 폴더 `chown`·`chmod 750` + ACL(`g:agent-common:x`) 적용 |
| 2단계 | `getfacl` 실행 시 앞 3개 경로 `No such file` | 경로 사이에 쉼표(`,`)를 넣어 파일명의 일부로 인식됨 | 쉼표 제거 후 공백으로 구분해 4개 폴더 ACL 정상 출력 |
| 3단계 | Boot Sequence `[2/5]`, `[3/5]` 실패 | 문서 예시(`t_secret.key`)와 실제 바이너리 기대값 불일치 | 에러 로그(`Expected: .../api_keys`) 확인 후 `AGENT_KEY_PATH` 및 `secret.key` 파일명 맞춤 |
| 3단계 | `ss -tulpn`에서 `15034` 포트 미표시 | 앱이 종료된 상태에서 포트 조회 | `nohup ./agent-app-linux-arm64 > /tmp/agent.out 2>&1 &` 백그라운드 실행 후 확인 |
| 4단계 | `agent-admin`의 `monitor.sh` 실행 시 `Permission denied` | `bin`에 SetGID가 없어 파일이 `agent-dev:agent-dev`로 생성, `750`에서 `other` 차단 | `chown agent-dev:agent-core` + `chmod 750`으로 소유자·그룹·권한 정렬 |
| 4단계 | 일반 계정(`agent-admin`)에서 `ufw status` 권한 오류 | `ufw`는 보안상 `root` 전용 명령 | `/etc/sudoers.d/agent-admin`에 `/usr/sbin/ufw status`만 `NOPASSWD` 최소 권한 위임 (`chmod 440`, `visudo -c`) |
| 4단계 | `unexpected EOF while looking for matching '"'` 및 방화벽 `exit 1` | `echo` 닫는 따옴표 누락 + 비활성 시 종료 금지 요구사항 누락 | 닫는 `"` 추가 및 `exit 1` 제거 후 `if ... else ... fi` 분기 적용 |
| 4단계 | `top` CPU 사용률이 항상 `100.0%`로 출력 | 유휴율 `100.0`일 때 고정 5칸 포맷 때문에 `ni,100.0 id,` 공백이 사라져 `$NF`가 문자열(`0`)로 계산됨 | `top -bn2 -d 0.2` + `awk` `gsub(/,/, " ")`로 쉼표를 공백 치환 후 `id` 앞 칸 계산 |
| 4단계 | 로그 경로 오타 (`/val/log/agent_app/monitor.log`) | `/var`와 `agent-app` 오타 | `/var/log/agent-app/monitor.log`로 수정 후 정상 누적 확인 |
| 5단계 | `crontab -e` 뒤에 스케줄을 인자로 넘겨 미등록 | `crontab -e`는 편집기를 여는 명령어, `>/dev/null 2>&1`로 에러 메시지 숨겨짐 | `crontab -e`로 편집기 진입 후 스케줄 작성·저장, `crontab -l` 및 로그 자동 증가 검증 |

## 6. 진행 기록 (Progress Log)

- **2026-12-07 (준비 · 1~2단계)**: Ubuntu 22.04 Docker 구성, SSH `20022`/Root 차단 & `ufw` 완료, 계정·그룹·권한(`2770` SetGID)·ACL 격리 검증 완료
- **2026-12-07~08 (3단계)**: `agent-admin` 환경 변수 5개, `secret.key`, `agent-app-linux-arm64` 백그라운드 실행(`Agent READY`, `15034` LISTEN) 및 증거 1~5번 확보 완료
- **2026-12-09~10 (4~5단계 · 최종 완료)**: `monitor.sh` 4개 블록 구현·디버깅, `cron` 매분 자동 실행 및 로그 누적 검증 완료, `README.md` 요구사항 수행 내역서 작성 완료
