#!/usr/bin/env bash

set -euo pipefail

HDFS_WORDCOUNT_OUTPUT="/tmp/wordcount-shadow-output"
HADOOP_EXAMPLES_JAR="${HADOOP_HOME}/share/hadoop/mapreduce/hadoop-mapreduce-examples-${HADOOP_VERSION}.jar"

wait_for_command() {
    local description="$1"
    local max_attempts="$2"
    local delay_seconds="$3"
    shift 3

    local attempt=1

    while ! "$@"; do
        if (( attempt >= max_attempts )); then
            echo "ERROR: ${description} is still unavailable after ${max_attempts} attempts." >&2
            return 1
        fi

        echo "${description} is unavailable. Attempt ${attempt}/${max_attempts}. Retrying in ${delay_seconds} seconds..."
        sleep "${delay_seconds}"
        ((attempt++))
    done

    echo "${description} is available."
}

check_hdfs() {
    hdfs dfs -ls / >/dev/null 2>&1
}
check_yarn() {
    yarn application -list >/dev/null 2>&1
}

# Ожидание тестовой среды
wait_for_command "HDFS" 5 5 check_hdfs
wait_for_command "YARN" 5 5 check_yarn
wait_for_command "/shadow.txt" 5 5 hdfs dfs -test -e /shadow.txt
wait_for_command "/delme" 5 5 hdfs dfs -test -d /delme

# 1. Создаем директорию /createme
echo "Creating /createme..."
hdfs dfs -mkdir -p /createme

# 2. Удалим директорию /delme
echo "Removing /delme..."
hdfs dfs -rm -r -skipTrash /delme || true

# 3. Создаем непустой файл /nonnull.txt
echo "Creating /nonnull.txt..."
printf '%s\n' "This file is not empty." \
    | hdfs dfs -put -f - /nonnull.txt

# Удаляем результат предыдущего запуска, если он есть
# (MapReduce не разрешает использовать существующую output-директорию)
echo "Removing previous wordcount output..."
hdfs dfs -rm -r -skipTrash "${HDFS_WORDCOUNT_OUTPUT}" || true

# 4. Выполним MapReduce wordcount через YARN для /shadow.txt
echo "Running MapReduce wordcount..."
hadoop jar "${HADOOP_EXAMPLES_JAR}" \
    wordcount \
    /shadow.txt \
    "${HDFS_WORDCOUNT_OUTPUT}"

if ! hdfs dfs -test -e "${HDFS_WORDCOUNT_OUTPUT}/_SUCCESS"; then
    echo "ERROR: MapReduce job did not produce _SUCCESS." >&2
    exit 1
fi

# 5. Получим количество вхождений слова Innsmouth
echo "Reading Innsmouth count..."
INNSMOUTH_COUNT="$(
    hdfs dfs -cat "${HDFS_WORDCOUNT_OUTPUT}"/part-* \
    | awk '$1 == "Innsmouth" { print $2; found = 1 } END { if (!found) print 0 }'
)"
echo "Innsmouth count: ${INNSMOUTH_COUNT}"

# Запись в файл
printf '%s\n' "${INNSMOUTH_COUNT}" \
    | hdfs dfs -put -f - /whataboutinsmouth.txt


echo "All tasks completed successfully."