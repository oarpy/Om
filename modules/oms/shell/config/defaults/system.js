.pragma library

var data = {
    "disks": ["/"],
    "language": "auto",
    "updateServiceEnabled": false,
    "idle": {
        "general": {
            "lock_cmd": "oms lock",
            "before_sleep_cmd": "loginctl lock-session",
            "after_sleep_cmd": "oms screen on"
        },
        "listeners": [
            {
                "timeout": 150,
                "onTimeout": "oms brightness 10 -s",
                "onResume": "oms brightness -r"
            },
            {
                "timeout": 300,
                "onTimeout": "loginctl lock-session"
            },
            {
                "timeout": 330,
                "onTimeout": "oms screen off",
                "onResume": "oms screen on"
            },
            {
                "timeout": 1800,
                "onTimeout": "oms suspend"
            }
        ]
    },
    "ocr": {
        "eng": true,
        "spa": true,
        "lat": false,
        "jpn": false,
        "chi_sim": false,
        "chi_tra": false,
        "kor": false
    },
    "pomodoro": {
        "workTime": 1500,
        "restTime": 300,
        "autoStart": false,
        "syncSpotify": false
    },
    "clipboard": {
        "tmpfs": false
    }
}
