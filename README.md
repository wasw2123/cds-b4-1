# 리눅스 서버 운영 및 시스템 관제 자동화 — 요구사항 수행 내역서

Ubuntu 22.04 LTS 리눅스 환경에서 다중 사용자 권한 분리, 네트워크 보안(SSH · UFW), 애플리케이션 배포 환경 구성, Bash 관제 자동화 스크립트(`monitor.sh`), 그리고 `cron` 주기 실행까지 서버 운영 전 과정을 설계·구축하고 검증한 수행 내역서입니다.

## 1. 실습 환경 및 제출 산출물

- **실습 환경**: Ubuntu 22.04 LTS (Docker 컨테이너 `ubuntu-port-test`, ARM64 / `--cap-add=NET_ADMIN`, `-p 20022:20022 -p 15034:15034`)
- **제출 산출물**
  1. **요구사항 수행 내역서**: 본 문서 (`README.md`) 및 증거 스크린샷 (`docs/screenshot/`)
  2. **자동화 스크립트**: `monitor.sh` (컨테이너 경로: `/home/agent-admin/agent-app/bin/monitor.sh`)
  3. **시스템 로그 순환 설정**: [`config/logrotate.d/agent-app`](./config/logrotate.d/agent-app) (시스템 적용 경로: `/etc/logrotate.d/agent-app`)
- **참고 문서**: [학습·진행 가이드](./docs/mission-guide.md) · [핵심 개념 사전](./docs/concepts.md)

## 2. 필수 증거 자료 체크리스트

| 번호 | 필수 증거 항목 | 상태 | 검증 기준 |
| :---: | :--- | :---: | :--- |
| 1 | SSH 포트 변경(`20022`) 및 Root 원격 접속 차단 | 완료 | `sshd -T`, `ss -tulpn` (`0.0.0.0:20022` LISTEN) |
| 2 | 방화벽(UFW) 활성화 및 `20022/tcp`, `15034/tcp`만 허용 | 완료 | `ufw status` (`Status: active`, 2개 포트 ALLOW) |
| 3 | 계정 3개(`agent-admin`/`dev`/`test`) · 그룹 2개(`agent-common`/`core`) 생성 | 완료 | `/etc/group`, `id`, `/etc/passwd` (`/bin/bash`) |
| 4 | 디렉토리 구조 및 권한(SetGID · ACL 포함) 확인 | 완료 | `ls -ld`, `getfacl`, `agent-test` 접근 격리 테스트 |
| 5 | 앱 Boot Sequence 5단계 `[OK]` 및 `Agent READY`, `15034` LISTEN | 완료 | `agent-app-linux-arm64` 실행, `ss -tulpn`, `ps aux` |
| 6 | `monitor.sh` 실행 결과(프로세스/포트/방화벽/리소스/경고) | 완료 | `agent-admin` 실행 출력 확인 |
| 7 | `/var/log/agent-app/monitor.log` 누적 기록 확인 | 완료 | `tail -n 10 /var/log/agent-app/monitor.log` |
| 8 | `crontab` 매분 실행 등록 및 자동 실행 확인(1분 후 로그 증가) | 완료 | `crontab -l`, `22:34:01` → `22:35:02` → `22:36:01` 누적 |

## 3. 단계별 수행 내역 및 증거 자료

### 3-1. 기본 보안 및 네트워크 설정 (SSH · UFW)

#### SSH 설정 변경
- `/etc/ssh/sshd_config` 원본 백업 후 `Port 20022`, `PermitRootLogin no` 적용
- 권한 분리 디렉토리(`/run/sshd`) 생성 후 `sshd -t` 문법 검사 통과 및 `service ssh restart` 적용
- `sshd -T | grep -E "port|permitrootlogin"` 및 `ss -tulpn`으로 `0.0.0.0:20022` / `[::]:20022` LISTEN 검증

![SSH 설정 최종 적용 값 확인](docs/screenshot/CleanShot%202026-12-07%20at%2012.59.25@2x.png)

![SSH 20022 포트 LISTEN 확인](docs/screenshot/CleanShot%202026-12-07%20at%2013.57.19@2x.png)

#### 방화벽(UFW) 화이트리스트 구성
- 방화벽 활성화 전 `ufw allow 20022/tcp`, `ufw allow 15034/tcp` 규칙을 선등록해 원격 접속 차단 사고 예방
- `ufw enable` 활성화 후 `ufw status`로 `Status: active` 및 허용 포트 2개(`20022/tcp`, `15034/tcp`)만 열려 있음을 확인

![UFW 방화벽 활성화 및 포트 2개 허용 확인](docs/screenshot/CleanShot%202026-12-07%20at%2012.20.04@2x.png)

### 3-2. 계정 · 그룹 · 권한 체계 (협업 + 최소 권한 + ACL)

#### 계정 및 그룹 구성
- **계정**: `agent-admin`(운영/cron), `agent-dev`(개발/`monitor.sh` 작성), `agent-test`(QA) — 3개 계정 모두 로그인 쉘 `/bin/bash` 통일
- **그룹**: `agent-common`(`agent-admin`, `agent-dev`, `agent-test`), `agent-core`(`agent-admin`, `agent-dev`)

![그룹 및 소속 멤버 확인](docs/screenshot/CleanShot%202026-12-07%20at%2013.09.59@2x.png)

![계정별 id 및 소속 그룹 확인](docs/screenshot/CleanShot%202026-12-07%20at%2013.59.01@2x.png)

![계정별 기본 쉘(/bin/bash) 확인](docs/screenshot/CleanShot%202026-12-07%20at%2014.21.19@2x.png)

#### 디렉토리 구조 · 권한 · ACL 정책

| 경로 | 소유자 : 그룹 | 권한 | ACL / 정책 |
| :--- | :--- | :---: | :--- |
| `/home/agent-admin` | `agent-admin : agent-admin` | `750` (`+`) | `setfacl -m g:agent-common:x` (홈 목록 비공개, 통과만 허용) |
| `/home/agent-admin/agent-app` | `agent-admin : agent-common` | `750` | 앱 루트 디렉토리 (`other` 차단) |
| `/home/agent-admin/agent-app/upload_files` | `agent-admin : agent-common` | `2770` (`+`) | SetGID + Default ACL(`g:agent-common:rwx`), 3명 협업 R/W |
| `/home/agent-admin/agent-app/api_keys` | `agent-admin : agent-core` | `2770` (`+`) | SetGID + Default ACL(`g:agent-core:rwx`), 핵심 2명 전용 |
| `/var/log/agent-app` | `agent-admin : agent-core` | `2770` (`+`) | SetGID + Default ACL(`g:agent-core:rwx`), 핵심 2명 전용 |

![디렉토리 소유자 및 권한(ls -ld) 확인](docs/screenshot/CleanShot%202026-12-07%20at%2014.09.57@2x.png)

![디렉토리 ACL(getfacl) 확인 1](docs/screenshot/CleanShot%202026-12-08%20at%2020.55.40.png)

![디렉토리 ACL(getfacl) 확인 2](docs/screenshot/CleanShot%202026-12-08%20at%2020.55.46.png)

- `su - agent-test` 전환 후 실전 격리 테스트: `upload_files` 쓰기 성공 / `api_keys` 읽기·쓰기 `Permission denied` 확인

![agent-test 권한 격리 테스트](docs/screenshot/CleanShot%202026-12-07%20at%2013.51.43@2x.png)

### 3-3. 애플리케이션 실행 환경 구성

#### 환경 변수 및 비밀 키 파일
- `agent-admin`의 `~/.bashrc`에 5개 환경 변수 영구 등록 후 `source ~/.bashrc` 반영
  ```bash
  export AGENT_HOME="/home/agent-admin/agent-app"
  export AGENT_PORT=15034
  export AGENT_UPLOAD_DIR="$AGENT_HOME/upload_files"
  export AGENT_KEY_PATH="$AGENT_HOME/api_keys"
  export AGENT_LOG_DIR="/var/log/agent-app"
  ```
- 실제 제공 바이너리(`agent-app-linux-arm64`) 검증 기준에 맞춰 `AGENT_KEY_PATH`는 디렉토리 경로(`/home/agent-admin/agent-app/api_keys`)로, 키 파일은 `secret.key`(`agent_api_key_test` 1줄, 권한 `640`)로 구성
- 일반 계정(`agent-admin`)으로 실행해 Boot Sequence 5단계 `[OK]` 및 `Agent READY` 확인 후, `nohup ./agent-app-linux-arm64 > /tmp/agent.out 2>&1 &`로 백그라운드 기동하여 `0.0.0.0:15034` LISTEN(`pid=4568`) 검증

![앱 Boot Sequence 5단계 OK 및 Agent READY 확인](docs/screenshot/CleanShot%202026-12-08%20at%2020.48.25.png)

![0.0.0.0:15034 포트 LISTEN 확인](docs/screenshot/CleanShot%202026-12-08%20at%2021.00.37.png)

![백그라운드 실행 프로세스(ps aux) 확인](docs/screenshot/CleanShot%202026-12-08%20at%2021.02.04.png)

### 3-4. 시스템 관제 자동화 스크립트 (`monitor.sh`)

- **파일 정책**: `/home/agent-admin/agent-app/bin/monitor.sh` — `chown agent-dev:agent-core`, `chmod 750` (`rwxr-x---`)
- **최소 권한 `sudoers` 위임**: `agent-admin`이 비밀번호 없이 방화벽 상태만 조회할 수 있도록 `/etc/sudoers.d/agent-admin`(`chmod 440`, `visudo -c` 검증)에 `/usr/sbin/ufw status` 1개 명령만 `NOPASSWD` 허용
- **핵심 구현 기능 (순수 Bash)**
  1. **Health Check (`exit 1`)**: `pgrep -f -n "agent-app-linux-arm64"`로 워커 PID 1개 확인 + `ss -tln | grep -q ":15034 "`로 포트 LISTEN 확인 (비정상 시 즉시 `exit 1`)
  2. **방화벽 점검 (경고 전용)**: `sudo ufw status` 비활성 시 `[WARNING]` 출력 후 종료하지 않고 계속 진행
  3. **자원 수집 및 임계값 경고**: `top -bn2 -d 0.2` + `awk`(`gsub(/,/, " ")`로 고정폭 공백 누락 방지), `free`, `df -P /`로 CPU · MEM · Root DISK 수집 후 `awk` 소수점 비교(`CPU > 20%`, `MEM > 10%`, `DISK > 80%`)
  4. **로그 기록 및 용량 관리**: `/var/log/agent-app/monitor.log`에 `[YYYY-MM-DD HH:MM:SS] PID:... CPU:..% MEM:..% DISK_USED:..%` 포맷 이어쓰기(`>>`), 기록 전 `stat -c%s`로 `10MB` 초과 시 `.9 → .10`부터 거꾸로 순환해 최대 10개 유지
  5. **`cron` 환경 대비**: 스크립트 상단에 `export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"` 고정

![monitor.sh 수동 실행 및 로그 기록 확인](docs/screenshot/CleanShot%202026-12-10%20at%2003.04.57.png)

### 3-5. 자동 실행 (`cron`) 등록 및 검증

- `root`에서 `service cron start`로 `cron` 데몬 기동
- `su - agent-admin`에서 `crontab -e`로 매분 실행 등록 및 `crontab -l` 확인
  ```cron
  * * * * * /home/agent-admin/agent-app/bin/monitor.sh >/dev/null 2>&1
  ```
- 1~2분 경과 후 `tail -n 10 /var/log/agent-app/monitor.log`에서 `22:34:01` → `22:35:02` → `22:36:01` 매분 자동 누적 확인

![agent-admin crontab 등록 확인](docs/screenshot/CleanShot%202026-12-10%20at%2007.37.55@2x.png)

![monitor.log 매분 자동 누적 확인](docs/screenshot/CleanShot%202026-12-10%20at%2007.36.04@2x.png)

### 3-6. 시스템 레벨 `logrotate` 구성 및 스크립트 회전 신뢰성 보장

용량 기반 로그 순환(10MB 초과 시 최대 10개 유지)은 **`monitor.sh` 내 스크립트 방식**과 **OS 표준 `logrotate` 설정**을 모두 갖추어 운영 환경에 따라 선택·적용할 수 있도록 구성했습니다.

#### 시스템 `logrotate` 설정 파일 (`/etc/logrotate.d/agent-app`)
저장소 내 [`config/logrotate.d/agent-app`](./config/logrotate.d/agent-app) 파일로 관리하며, 서버의 `/etc/logrotate.d/agent-app`에 배포합니다.

```text
/var/log/agent-app/monitor.log {
    su agent-admin agent-core
    size 10M
    rotate 10
    missingok
    notifempty
    copytruncate
    create 660 agent-admin agent-core
}
```

| 지시어 | 역할 및 선정 근거 |
| :--- | :--- |
| `su agent-admin agent-core` | `/var/log/agent-app`이 `2770` 그룹 쓰기 가능 디렉토리이므로, `root` 권한 회전 시 발생하는 `insecure permissions` 거부를 방지하고 최소 권한으로 회전 수행 |
| `size 10M` / `rotate 10` | 로그 크기가 10MB를 초과할 때만 회전하고 `.1`~`.10`까지 최대 10개 보관 |
| `missingok` / `notifempty` | 로그 파일이 아직 없거나 비어 있을 때 불필요한 오류·빈 회전 파일 생성 방지 |
| `copytruncate` | 프로세스가 파일 디스크립터를 열고 기록 중이어도 복사 후 원본을 비워 로그 유실·재시작 없이 안전하게 순환 |
| `create 660 agent-admin agent-core` | 회전 후 신규 로그 파일의 소유자·그룹·권한을 기존 정책(`agent-core` 협업, `other` 차단)과 동일하게 유지 |

- **적용 및 문법·동작 사전 검증 (Dry-run)**
  ```bash
  sudo cp /workspace/config/logrotate.d/agent-app /etc/logrotate.d/agent-app
  sudo chmod 644 /etc/logrotate.d/agent-app
  sudo logrotate -d /etc/logrotate.d/agent-app
  ```

#### 스크립트 기반 회전의 작동·권한·동시실행 신뢰성 보장
1. **권한 및 소유권 보장**:
   - `/var/log/agent-app` 디렉토리에 SetGID(`2770`)와 Default ACL(`g:agent-core:rwx`)이 적용되어 있으며, `monitor.sh`는 `agent-admin`의 `crontab`으로 실행됩니다.
   - 따라서 `mv` 기반 역순 회전(`.9 → .10`, ..., `monitor.log → monitor.log.1`)과 `>>`로 새로 생성되는 `monitor.log` 모두 `agent-admin:agent-core` 소유·그룹을 유지하며 `agent-test` 및 외부 계정의 접근을 차단합니다.
2. **동시 실행(Concurrency / Race Condition) 방지**:
   - `monitor.sh`는 1분 주기 `cron`으로 실행되고 1회 수행 시간이 약 0.5초 미만이라 정상 상태에서 겹칠 가능성은 매우 낮습니다.
   - 다만 시스템 부하 지연이나 수동 실행이 겹칠 경우 두 프로세스가 동시에 `mv` 순환을 수행해 로그가 유실되는 경쟁 상태(Race Condition)를 원천 차단하려면, `flock` 기반 배타적 잠금(Non-blocking Lock)을 적용합니다.
   ```bash
   # crontab에 flock 적용 예시
   * * * * * /usr/bin/flock -n /tmp/agent-monitor.lock /home/agent-admin/agent-app/bin/monitor.sh >/dev/null 2>&1
   ```
   - `flock -n`은 이전 실행이 잠금을 쥐고 있으면 대기하지 않고 즉시 종료해 중복 회전과 프로세스 누적을 방지합니다.
3. **시스템 `logrotate`와 스크립트 회전의 역할 분리**:
   - 실제 운영 서버에 `/etc/logrotate.d/agent-app`를 활성화할 때는 이중 회전으로 인한 파일 번호 꼬임을 막기 위해 `monitor.sh` 내부 회전 블록을 비활성화하고 `logrotate` 단일 주체로 일원화하는 것을 원칙으로 합니다.

## 4. 과제 핵심 목표 정리

1. **SSH 포트 변경 및 Root 원격 접속 차단**: 기본 22번 포트는 자동화 스캔·무차별 대입 공격의 최우선 표적이며, `root` 직접 로그인을 막고 일반 계정 + `sudo`를 써야 공격 표면을 줄이고 작업자별 감사 추적(Audit)이 가능합니다.
2. **방화벽 화이트리스트 정책**: 기본 인바운드 차단(Default Deny) 상태에서 꼭 필요한 서비스 포트(`20022/tcp`, `15034/tcp`)만 명시적으로 허용해 불필요한 포트 노출을 원천 차단합니다.
3. **역할 기반 계정/그룹과 ACL 분리**: 공유 협업 영역(`upload_files` → `agent-common`)과 민감 영역(`api_keys`, `/var/log/agent-app` → `agent-core`)을 격리하고, SetGID(`2770`)로 그룹 상속을, ACL(`g:agent-common:x`, Default ACL)로 최소 통과·권한 상속을 보장합니다.
4. **환경 변수로 실행 환경 고정**: 경로·포트·키 위치를 코드와 분리해 환경별 재사용성과 보안을 높이고, `~/.bashrc` + `export` + `source`로 영구 반영 후 `env`로 검증합니다.
5. **Bash 관제 자동화 흐름**: 프로세스·포트 생존 여부를 우선 판별(실패 시 `exit 1`)하고, 방화벽과 CPU/메모리/디스크 수치를 정형 로그로 남겨 장애 시 시계열 데이터로 원인을 추적할 수 있게 합니다.
6. **`cron` 주기 실행과 로그 보존 정책**: 사람 개입 없이 매분 상태를 수집하되, 로그가 무한정 쌓여 디스크 고갈(Disk Full) 장애로 이어지지 않도록 크기 기반 순환(10MB/10개)과 기간별 압축·삭제 정책이 필수입니다.

## 5. 주요 트러블슈팅 요약

| 영역 | 발생 이슈 | 원인 및 해결 |
| :--- | :--- | :--- |
| Docker 환경 | `docker run -d` 즉시 종료 / `sshd -t` `/run/sshd` 누락 | PID 1 유지용 `-dit` + 방화벽용 `--cap-add=NET_ADMIN` 적용, `service ssh start`로 `/run/sshd` 생성 |
| 권한 · 쉘 | 상위 폴더 `777 root:root`, `upload-files` 오타, 기본 쉘 `/bin/sh` | `mv`로 `upload_files` 수정, `chown`/`chmod 750` + ACL(`g:agent-common:x`) 적용, `usermod -s /bin/bash` 통일 |
| 앱 실행 | 문서(`t_secret.key`)와 실제 바이너리 기대값 불일치 | 부팅 에러 로그(`Expected: .../api_keys`) 확인 후 `AGENT_KEY_PATH` 및 `secret.key`로 정렬 |
| `monitor.sh` | `agent-admin` 실행 시 `Permission denied`, `ufw status` 권한 오류 | `chown agent-dev:agent-core` + `chmod 750` 적용, `/etc/sudoers.d/agent-admin`에 `/usr/sbin/ufw status`만 `NOPASSWD` 위임 |
| CPU 파싱 | `top` CPU 사용률이 항상 `100.0%` 출력 | 유휴율 `100.0`일 때 5칸 고정폭(`ni,100.0 id,`) 공백 누락 → `top -bn2 -d 0.2` + `awk` `gsub(/,/, " ")`로 해결 |
| `cron` 등록 | `crontab -e` 뒤에 스케줄을 인자로 넘겨 미등록 | `crontab -e`로 편집기를 연 뒤 스케줄 작성·저장하고 `crontab -l` 및 `monitor.log` 증가로 검증 |

## 6. 운영 확장 및 장애 대응 가이드

### 6-1. 감시 대상을 웹서버(Nginx / Apache)로 전환 시 체크리스트

현재 `agent-app` 기준의 관제 체계(`monitor.sh`, UFW, `logrotate`)를 실무 웹서버(Nginx 또는 Apache)로 전환할 때 반드시 수정·검증해야 하는 매핑 포인트입니다.

| 전환 항목 | 현재 (`agent-app`) | 웹서버 전환 (`Nginx` / `Apache`) | 핵심 변경 포인트 |
| :--- | :--- | :--- | :--- |
| **프로세스 이름** | `agent-app-linux-arm64` | `nginx` 또는 `apache2`(`httpd`) | Master + 다수 Worker 구조이므로 `pgrep -x nginx` 또는 PID 파일(`/run/nginx.pid`)로 Master 생존과 Worker 수 함께 확인 |
| **리스닝 포트** | `15034/tcp` | `80/tcp` (HTTP), `443/tcp` (HTTPS) | `ss -tln` 감시 포트를 `:80 ` · `:443 `으로 변경하고, UFW에서 `80/tcp`, `443/tcp` 허용 및 미사용 `15034/tcp` 규칙 삭제 |
| **로그 경로 · 회전** | `/var/log/agent-app/monitor.log` | `/var/log/nginx/access.log`, `error.log` (`/var/log/apache2/`) | 접속 로그 증가 속도가 빠르므로 `daily` + `maxsize` + `compress` 병행, 회전 후 `postrotate`로 `USR1` 시그널 전송해 로그 재오픈 |
| **임계값 · 헬스 체크** | CPU `> 20%`, MEM `> 10%`, DISK `> 80%` | CPU `> 75%`, MEM `> 80%`, DISK `> 80%` + HTTP 상태 코드 | 웹 트래픽 스파이크에 맞춰 임계값 상향 조정, 단순 포트 LISTEN 외 HTTP 2xx/3xx 응답 코드 검증(`curl`) 추가 |
| **실행 계정 · 권한** | `agent-admin:agent-core` | `www-data:www-data` (Ubuntu 기준) | Master는 `80/443` 바인딩을 위해 `root` 기동 후 Worker를 `www-data`로 강등, `logrotate`의 `su www-data adm` 및 로그 디렉토리 권한 정렬 |

#### 웹서버 전환 실무 체크리스트
- [ ] **프로세스 감지 수정**: `monitor.sh`의 `pgrep` 대상을 웹서버 프로세스명(`nginx`/`apache2`)으로 변경하고, Master PID(`/run/nginx.pid`) 존재 여부와 Worker 프로세스 생존 확인
- [ ] **포트 및 방화벽 전환**: `ss -tln` 점검 포트를 `80`/`443`으로 교체하고 `ufw allow 80/tcp`, `ufw allow 443/tcp` 추가 및 기존 `15034/tcp` 규칙 정리
- [ ] **애플리케이션 레벨 헬스 체크 추가**: 포트가 열려 있어도 `502 Bad Gateway`·`503 Service Unavailable` 상태일 수 있으므로 HTTP 응답 코드 및 타임아웃 점검 추가
- [ ] **로그 경로 및 `logrotate` 재구성**: 웹서버 `access.log`/`error.log` 경로를 감시·수집 대상에 반영하고, `delaycompress`·`sharedscripts`·`postrotate`(재로드/USR1) 옵션 적용
- [ ] **자원 임계값 재조정**: 정적 테스트 기준(`CPU 20%`, `MEM 10%`)을 운영 웹서버 평상시 베이스라인에 맞춰 재설정(예: CPU `75~80%`, MEM `80%`, DISK `80%`, 5xx 에러 급증 감지)
- [ ] **실행 계정 및 `sudoers` 점검**: 웹서버 계정(`www-data`)과 관제 실행 계정(`agent-admin`) 간 로그 읽기 권한(`adm` 그룹 등) 확인 및 불필요한 권한 제거

### 6-2. "프로세스는 있는데 포트 미개방(Not LISTEN)" 원인 및 단계별 점검 절차

`pgrep` / `ps`에서는 프로세스가 살아 있는데 `ss -tln`에서 기대 포트가 열리지 않은(프로세스-포트 불일치) 상황의 주요 원인과 단계별 점검 절차입니다.

#### 주요 발생 원인
1. **포트 충돌 (`Address already in use`)**: 다른 서비스나 이전 잔존 프로세스가 이미 해당 포트를 점유하고 있어 바인딩에 실패한 경우
2. **특권 포트 바인딩 권한 부족 (`Permission denied`)**: 일반 계정이 1024 미만 포트(`80`, `443` 등)에 바인딩하려다 권한이 부족해 실패한 경우
3. **바인딩 인터페이스 불일치 (`127.0.0.1` vs `0.0.0.0`)**: 프로세스가 모든 인터페이스(`0.0.0.0`)가 아닌 루프백(`127.0.0.1`)에만 바인딩되어 외부 접속이 불가능한 경우
4. **초기화 지연 · 행(Hang) · 좀비 상태**: 프로세스는 시작됐으나 환경 변수·키 파일·DB 연결 대기 중 멈추어 `listen()` 단계에 도달하지 못했거나, 좀비(`Z`) 상태인 경우
5. **방화벽 및 네트워크 계층 차단**: 앱 자체는 정상 LISTEN 중이나 UFW 정책(`DENY`) 또는 Docker 포트 포워딩(`-p`) 누락으로 외부에서 포트가 닫혀 보이는 경우

#### 단계별 점검 절차

1. **1단계 — 프로세스 상태 및 실행 인자 확인**
   - 프로세스가 정상 동작 중인지(`S`/`R`), 좀비(`Z`)·멈춤(`D`/`T`) 상태인지, 올바른 계정과 설정으로 기동됐는지 확인합니다.
   - 확인 명령: `ps -ef | grep agent-app`, `ps -o pid,ppid,user,stat,etime,cmd -p <PID>`
2. **2단계 — 리스닝 소켓 및 포트 점유 프로세스 확인 (`ss` / `lsof`)**
   - 해당 포트를 어떤 프로세스가 점유하고 있는지, 그리고 대상 PID가 실제로 어떤 IP·포트(`127.0.0.1` vs `0.0.0.0`)에 바인딩했는지 대조합니다.
   - 확인 명령: `ss -tulpn | grep 15034`, `lsof -i :15034`, `lsof -Pan -p <PID> -i`
3. **3단계 — 애플리케이션 부팅·에러 로그에서 바인딩/권한 오류 확인**
   - `Address already in use`, `Permission denied`, `Key not found` 등 `listen()` 이전 실패 원인을 로그에서 직접 확인합니다.
   - 확인 명령: `tail -n 50 /tmp/agent.out`, `tail -n 50 /var/log/agent-app/monitor.log` (systemd 환경은 `journalctl -u <service> -n 50`)
4. **4단계 — 방화벽(UFW) 및 컨테이너 포트 매핑 점검**
   - 로컬에서는 LISTEN 중인데 외부 접속이 안 된다면 방화벽 규칙과 컨테이너 포트 포워딩을 점검합니다.
   - 확인 명령: `ufw status verbose`, 호스트에서 `docker ps`로 `PORTS` 매핑 확인
5. **5단계 — 로컬 vs 외부 연결 테스트로 차단 계층 분리**
   - 서버 내부(`127.0.0.1:15034`) 접속은 성공하고 외부 IP 접속만 실패하면 **바인딩 주소 또는 방화벽** 문제이며, 내부 접속도 실패하면 **애플리케이션 바인딩/초기화 오류**로 확정합니다.

### 6-3. 로그 급증(디스크 고갈) 시 단계별 대응 절차 (단기 · 중기 · 장기)

로그가 비정상적으로 급증해 디스크 사용률이 임계값(`80%` 이상)에 도달했을 때는 **서비스 무중단 용량 확보(단기) → 회전·보존 정책 정비(중기) → 재발 방지 모니터링(장기)**의 3단계로 분리해 대응합니다.

| 단계 | 목표 | 핵심 조치 |
| :--- | :--- | :--- |
| **단기 (즉시 대응)** | 서비스 중단 없이 긴급 디스크 공간 확보 | 대용량 로그 식별, 오래된 회전 파일 즉시 삭제, 활성 로그는 `truncate`로 안전 비우기 |
| **중기 (회전 · 정책)** | 로그 팽창 재발 억제 및 원인 제거 | `logrotate` 강제 적용·압축(`compress`) 활성화, 보존 기간(7일 압축/30일 삭제) 정립, 과다 로깅 원인(DEBUG/에러 루프) 수정 |
| **장기 (모니터링 · 구조)** | 디스크 고갈 사전 예방 및 영향 격리 | 단계별 디스크·증가율 알람(80%/90%), `/var/log` 별도 파티션 분리, 중앙 로그 수집기(Loki/ELK 등) 이관 |

#### 1단계 — 단기(즉시) 긴급 로그 삭제 및 공간 확보 절차
1. **원인 파일 및 용량 즉시 파악**: 디스크 잔여량과 로그 디렉토리 내 대용량 파일을 먼저 확인합니다.
   - 확인 명령: `df -h`, `du -sh /var/log/agent-app/* | sort -hr`
2. **원인 분석용 최소 구간 백업**: 로그를 지우기 전에 급증 원인을 추적할 수 있도록 마지막 에러 구간만 별도 경로에 짧게 보관합니다.
   - 명령 예시: `tail -n 1000 /var/log/agent-app/monitor.log > /tmp/monitor_incident_tail.log`
3. **비활성(회전 완료) 과거 로그 즉시 삭제**: 현재 프로세스가 쓰고 있지 않은 오래된 백업 로그(`.2`~`.10` 등)부터 우선 삭제해 빠르게 공간을 확보합니다.
   - 명령 예시: `find /var/log/agent-app -name "monitor.log.*" -mtime +7 -delete`
4. **현재 기록 중인 활성 로그는 `rm` 대신 `truncate`로 안전 비우기**:
   - **주의**: 프로세스가 열어두고 기록 중인 로그 파일을 단순 `rm`으로 지우면 파일 이름만 사라지고 파일 디스크립터(FD)가 남아 **실제 디스크 공간이 반환되지 않습니다**(`lsof +L1`에서 `(deleted)`로 점유 유지).
   - 따라서 활성 로그는 프로세스 재시작 없이 크기만 `0`바이트로 초기화하는 **`truncate`** 또는 리다이렉션으로 비웁니다.
   - 명령 예시: `truncate -s 0 /var/log/agent-app/monitor.log` (또는 `: > /var/log/agent-app/monitor.log`)
5. **공간 회복 검증**: `df -h`로 디스크 사용률이 안전 구간으로 내려왔는지 즉시 확인합니다.

#### 2단계 — 중기(로그 회전 및 보존 정책 정비)
1. **시스템 `logrotate` 즉시 적용 및 압축 추가**: `/etc/logrotate.d/agent-app`에 `compress`, `delaycompress`, `maxsize` 옵션을 반영해 회전된 로그 용량을 80~90% 절감하고 `logrotate -f /etc/logrotate.d/agent-app`로 정상 동작을 검증합니다.
2. **기간 기반 자동 정리 도입**: 7일 경과 로그는 `gzip`으로 압축 아카이브하고 30일 경과 압축 파일은 자동 삭제하도록 정책을 고정합니다.
3. **로그 급증 근본 원인 제거**: 1단계에서 백업한 로그를 분석해 반복 에러 루프나 과도한 `DEBUG` 로그 출력을 `INFO`/`WARN` 수준으로 조정합니다.

#### 3단계 — 장기(모니터링 고도화 및 아키텍처 개선)
1. **다단계 임계값 및 증가율 모니터링**: `monitor.sh`의 디스크 경고(`80%`)를 `80% WARNING` / `90% CRITICAL`로 세분화하고, 단순 사용률 외에 **시간당 로그 증가 속도(MB/h)** 이상 징후를 감지해 외부 알림(Slack/이메일/웹훅)과 연동합니다.
2. **로그 전용 파티션 분리**: `/var/log`를 루트(`/`)와 별도 볼륨·파티션으로 마운트해 로그가 폭주하더라도 OS 전체가 멈추는 장애를 원천 격리합니다.
3. **중앙 집중식 로그 파이프라인 전환**: 장기 보관·검색이 필요한 로그는 중앙 로그 시스템(ELK Stack, Grafana Loki, CloudWatch 등)으로 실시간 전송하고, 개별 서버 로컬 디스크에는 최근 1~3일 치만 최소 보관합니다.
