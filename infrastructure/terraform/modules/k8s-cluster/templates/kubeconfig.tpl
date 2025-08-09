apiVersion: v1
clusters:
- cluster:
    certificate-authority-data: ${cluster_ca}
    server: ${endpoint}
  name: ${cluster_name}
contexts:
- context:
    cluster: ${cluster_name}
    user: ${cluster_name}
  name: ${cluster_name}
current-context: ${cluster_name}
kind: Config
preferences: {}
users:
- name: ${cluster_name}
  user:
    exec:
      apiVersion: client.authentication.k8s.io/v1beta1
      command: ${aws_authenticator_command}
      args:
%{ for arg in aws_authenticator_command_args ~}
        - "${arg}"
%{ endfor ~}
%{ for arg in aws_authenticator_additional_args ~}
        - "${arg}"
%{ endfor ~}
%{ if length(aws_authenticator_env_variables) > 0 ~}
      env:
%{ for k, v in aws_authenticator_env_variables ~}
        - name: "${k}"
          value: "${v}"
%{ endfor ~}
%{ endif ~}
