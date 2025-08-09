{{/*
Expand the name of the chart.
*/}}
{{- define "microservice-template.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "microservice-template.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "microservice-template.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "microservice-template.labels" -}}
helm.sh/chart: {{ include "microservice-template.chart" . }}
{{ include "microservice-template.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: microservices-platform
{{- end }}

{{/*
Selector labels
*/}}
{{- define "microservice-template.selectorLabels" -}}
app.kubernetes.io/name: {{ include "microservice-template.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "microservice-template.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "microservice-template.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Create the name of the configmap
*/}}
{{- define "microservice-template.configMapName" -}}
{{- default (include "microservice-template.fullname" .) .Values.configMap.name }}
{{- end }}

{{/*
Create the name of the secret
*/}}
{{- define "microservice-template.secretName" -}}
{{- default (include "microservice-template.fullname" .) .Values.secret.name }}
{{- end }}

{{/*
Create the service name
*/}}
{{- define "microservice-template.serviceName" -}}
{{- default (include "microservice-template.fullname" .) .Values.service.name }}
{{- end }}

{{/*
Create image pull secret name
*/}}
{{- define "microservice-template.imagePullSecrets" -}}
{{- if .Values.global.imagePullSecrets }}
imagePullSecrets:
{{- range .Values.global.imagePullSecrets }}
  - name: {{ . }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Generate certificates for webhook
*/}}
{{- define "microservice-template.webhook-certs" -}}
{{- $ca := genCA "microservice-webhook-ca" 365 }}
{{- $cert := genSignedCert (include "microservice-template.fullname" .) nil (list (printf "%s.%s.svc" (include "microservice-template.fullname" .) .Release.Namespace) (printf "%s.%s.svc.cluster.local" (include "microservice-template.fullname" .) .Release.Namespace)) 365 $ca }}
tls.crt: {{ $cert.Cert | b64enc }}
tls.key: {{ $cert.Key | b64enc }}
ca.crt: {{ $ca.Cert | b64enc }}
{{- end }}

{{/*
Common environment variables
*/}}
{{- define "microservice-template.commonEnv" -}}
- name: SERVICE_NAME
  value: {{ include "microservice-template.name" . }}
- name: SERVICE_VERSION
  value: {{ .Chart.AppVersion | quote }}
- name: NAMESPACE
  valueFrom:
    fieldRef:
      fieldPath: metadata.namespace
- name: POD_NAME
  valueFrom:
    fieldRef:
      fieldPath: metadata.name
- name: POD_IP
  valueFrom:
    fieldRef:
      fieldPath: status.podIP
- name: NODE_NAME
  valueFrom:
    fieldRef:
      fieldPath: spec.nodeName
{{- end }}

{{/*
Database URL generation
*/}}
{{- define "microservice-template.databaseURL" -}}
{{- if .Values.database.enabled }}
{{- $protocol := .Values.database.type }}
{{- $host := .Values.database.host }}
{{- $port := .Values.database.port }}
{{- $database := .Values.database.name }}
{{- $username := .Values.database.username }}
{{- $password := .Values.database.password }}
{{- $ssl := .Values.database.ssl }}
{{- printf "%s://%s:%s@%s:%v/%s?sslmode=%s" $protocol $username $password $host $port $database (ternary "require" "disable" $ssl) }}
{{- end }}
{{- end }}

{{/*
Redis URL generation
*/}}
{{- define "microservice-template.redisURL" -}}
{{- if .Values.redis.enabled }}
{{- $host := .Values.redis.host }}
{{- $port := .Values.redis.port }}
{{- $database := .Values.redis.database }}
{{- $password := .Values.redis.password }}
{{- if $password }}
{{- printf "redis://:%s@%s:%v/%v" $password $host $port $database }}
{{- else }}
{{- printf "redis://%s:%v/%v" $host $port $database }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Message Queue URL generation
*/}}
{{- define "microservice-template.messageQueueURL" -}}
{{- if .Values.messageQueue.enabled }}
{{- if eq .Values.messageQueue.type "rabbitmq" }}
{{- $host := .Values.messageQueue.host }}
{{- $port := .Values.messageQueue.port }}
{{- $username := .Values.messageQueue.username }}
{{- $password := .Values.messageQueue.password }}
{{- $vhost := .Values.messageQueue.vhost }}
{{- printf "amqp://%s:%s@%s:%v%s" $username $password $host $port $vhost }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Validate required values
*/}}
{{- define "microservice-template.validateValues" -}}
{{- if not .Values.deployment.image.repository }}
{{- fail "deployment.image.repository is required" }}
{{- end }}
{{- if and .Values.database.enabled (not .Values.database.host) }}
{{- fail "database.host is required when database.enabled is true" }}
{{- end }}
{{- if and .Values.redis.enabled (not .Values.redis.host) }}
{{- fail "redis.host is required when redis.enabled is true" }}
{{- end }}
{{- if and .Values.messageQueue.enabled (not .Values.messageQueue.host) }}
{{- fail "messageQueue.host is required when messageQueue.enabled is true" }}
{{- end }}
{{- end }}
