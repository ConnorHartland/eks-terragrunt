package test

import (
	"fmt"
	"testing"
	"time"

	"github.com/gruntwork-io/terratest/modules/aws"
	"github.com/gruntwork-io/terratest/modules/k8s"
	"github.com/gruntwork-io/terratest/modules/retry"
	"github.com/gruntwork-io/terratest/modules/shell"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const (
	clusterName = "helios-poc"
	awsRegion   = "us-west-2"
)

// TestHeliosPOCInfrastructure validates the full Terraform deployment
func TestHeliosPOCInfrastructure(t *testing.T) {
	t.Parallel()

	// Run terragrunt plan first to validate configuration
	t.Run("TerragruntPlan", func(t *testing.T) {
		cmd := shell.Command{
			Command:    "terragrunt",
			Args:       []string{"run-all", "plan", "--terragrunt-non-interactive"},
			WorkingDir: "../env/poc",
		}
		output := shell.RunCommandAndGetOutput(t, cmd)
		assert.NotContains(t, output, "Error:")
	})
}

// TestClusterActive verifies the EKS cluster is running
func TestClusterActive(t *testing.T) {
	cluster := aws.GetEksCluster(t, awsRegion, clusterName)
	assert.Equal(t, "ACTIVE", *cluster.Status)
	assert.Equal(t, "1.35", *cluster.Version)
}

// TestCapabilitiesActive verifies all EKS capabilities are active
func TestCapabilitiesActive(t *testing.T) {
	capabilities := []string{"argocd", "ack", "kro"}

	for _, cap := range capabilities {
		t.Run(cap, func(t *testing.T) {
			// Poll for capability status with retries
			retry.DoWithRetry(t, fmt.Sprintf("Check %s capability", cap), 20, 30*time.Second, func() (string, error) {
				cmd := shell.Command{
					Command: "aws",
					Args: []string{
						"eks", "describe-capability",
						"--cluster-name", clusterName,
						"--capability-name", cap,
						"--region", awsRegion,
						"--query", "capability.status",
						"--output", "text",
					},
				}
				output := shell.RunCommandAndGetOutput(t, cmd)
				if output != "ACTIVE" {
					return "", fmt.Errorf("capability %s status: %s (expected ACTIVE)", cap, output)
				}
				return output, nil
			})
		})
	}
}

// TestKubeconfig verifies cluster connectivity
func TestKubeconfig(t *testing.T) {
	// Update kubeconfig
	cmd := shell.Command{
		Command: "aws",
		Args: []string{
			"eks", "update-kubeconfig",
			"--name", clusterName,
			"--region", awsRegion,
		},
	}
	shell.RunCommand(t, cmd)

	// Verify kubectl works
	options := k8s.NewKubectlOptions("", "", "default")
	nodes := k8s.GetNodes(t, options)
	require.NotEmpty(t, nodes, "Expected at least one node from Auto Mode")

	// Verify nodes are Ready
	for _, node := range nodes {
		for _, condition := range node.Status.Conditions {
			if condition.Type == "Ready" {
				assert.Equal(t, "True", string(condition.Status),
					fmt.Sprintf("Node %s is not Ready", node.Name))
			}
		}
	}
}

// TestKMSKey verifies the encryption key exists and is attached
func TestKMSKey(t *testing.T) {
	cluster := aws.GetEksCluster(t, awsRegion, clusterName)

	// Verify encryption config exists
	require.NotEmpty(t, cluster.EncryptionConfig, "Cluster should have encryption config")
	assert.Contains(t, cluster.EncryptionConfig[0].Resources, "secrets",
		"Secrets should be encrypted")
	assert.NotNil(t, cluster.EncryptionConfig[0].Provider.KeyArn,
		"KMS key ARN should be set")
}

// TestVPCEndpoints verifies VPC endpoints exist
func TestVPCEndpoints(t *testing.T) {
	expectedServices := []string{"ecr.api", "ecr.dkr", "sts", "ssm"}

	for _, svc := range expectedServices {
		t.Run(svc, func(t *testing.T) {
			cmd := shell.Command{
				Command: "aws",
				Args: []string{
					"ec2", "describe-vpc-endpoints",
					"--filters", fmt.Sprintf("Name=service-name,Values=com.amazonaws.%s.%s", awsRegion, svc),
					"--query", "VpcEndpoints[0].State",
					"--output", "text",
					"--region", awsRegion,
				},
			}
			output := shell.RunCommandAndGetOutput(t, cmd)
			assert.Equal(t, "available", output,
				fmt.Sprintf("VPC endpoint for %s should be available", svc))
		})
	}
}

// TestTeardown verifies clean destroy (run last)
// Capabilities are Terraform-managed (aws_eks_capability resources), so
// terragrunt run-all destroy handles their deletion in dependency order.
// Do NOT manually delete capabilities first — that leaves Terraform state orphaned.
func TestTeardown(t *testing.T) {
	if testing.Short() {
		t.Skip("Skipping teardown in short mode")
	}

	cmd := shell.Command{
		Command:    "terragrunt",
		Args:       []string{"run-all", "destroy", "--terragrunt-non-interactive"},
		WorkingDir: "../env/poc",
	}
	output := shell.RunCommandAndGetOutput(t, cmd)
	assert.NotContains(t, output, "Error:")
}
