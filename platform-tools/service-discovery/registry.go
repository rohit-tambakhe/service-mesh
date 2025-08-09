package main

import (
	"sync"
	"time"
)

// ServiceRegistry manages the registry of discovered services
type ServiceRegistry struct {
	services    map[string]*ServiceInfo // key: namespace/name
	mutex       sync.RWMutex
	startTime   time.Time
	lastSync    time.Time
}

// NewServiceRegistry creates a new service registry
func NewServiceRegistry() *ServiceRegistry {
	return &ServiceRegistry{
		services:  make(map[string]*ServiceInfo),
		startTime: time.Now(),
		lastSync:  time.Now(),
	}
}

// RegisterService registers a new service
func (sr *ServiceRegistry) RegisterService(service *ServiceInfo) {
	sr.mutex.Lock()
	defer sr.mutex.Unlock()
	
	key := sr.getServiceKey(service.Namespace, service.Name)
	service.LastUpdated = time.Now()
	sr.services[key] = service
	sr.lastSync = time.Now()
}

// UpdateService updates an existing service
func (sr *ServiceRegistry) UpdateService(namespace, name string, updates *ServiceInfo) bool {
	sr.mutex.Lock()
	defer sr.mutex.Unlock()
	
	key := sr.getServiceKey(namespace, name)
	if existing, exists := sr.services[key]; exists {
		// Update fields that are provided
		if updates.ClusterIP != "" {
			existing.ClusterIP = updates.ClusterIP
		}
		if len(updates.Ports) > 0 {
			existing.Ports = updates.Ports
		}
		if len(updates.Endpoints) > 0 {
			existing.Endpoints = updates.Endpoints
		}
		if len(updates.Labels) > 0 {
			existing.Labels = updates.Labels
		}
		if len(updates.Annotations) > 0 {
			existing.Annotations = updates.Annotations
		}
		if updates.Health.Status != "" {
			existing.Health = updates.Health
		}
		if updates.Metadata.Version != "" {
			existing.Metadata = updates.Metadata
		}
		
		existing.LastUpdated = time.Now()
		sr.lastSync = time.Now()
		return true
	}
	return false
}

// DeregisterService removes a service from the registry
func (sr *ServiceRegistry) DeregisterService(namespace, name string) bool {
	sr.mutex.Lock()
	defer sr.mutex.Unlock()
	
	key := sr.getServiceKey(namespace, name)
	if _, exists := sr.services[key]; exists {
		delete(sr.services, key)
		sr.lastSync = time.Now()
		return true
	}
	return false
}

// GetService retrieves a specific service
func (sr *ServiceRegistry) GetService(namespace, name string) *ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	key := sr.getServiceKey(namespace, name)
	if service, exists := sr.services[key]; exists {
		// Return a copy to avoid external modifications
		return sr.copyService(service)
	}
	return nil
}

// GetAllServices returns all registered services
func (sr *ServiceRegistry) GetAllServices() []*ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	services := make([]*ServiceInfo, 0, len(sr.services))
	for _, service := range sr.services {
		services = append(services, sr.copyService(service))
	}
	return services
}

// GetServicesByNamespace returns services in a specific namespace
func (sr *ServiceRegistry) GetServicesByNamespace(namespace string) []*ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	var services []*ServiceInfo
	for _, service := range sr.services {
		if service.Namespace == namespace {
			services = append(services, sr.copyService(service))
		}
	}
	return services
}

// GetServiceCount returns the total number of registered services
func (sr *ServiceRegistry) GetServiceCount() int {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	return len(sr.services)
}

// GetHealthyServiceCount returns the number of healthy services
func (sr *ServiceRegistry) GetHealthyServiceCount() int {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	count := 0
	for _, service := range sr.services {
		if service.Health.Status == "healthy" {
			count++
		}
	}
	return count
}

// GetLastSyncTime returns the last sync time
func (sr *ServiceRegistry) GetLastSyncTime() time.Time {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	return sr.lastSync
}

// GetStartTime returns the start time of the registry
func (sr *ServiceRegistry) GetStartTime() time.Time {
	return sr.startTime
}

// GetServicesByLabel returns services matching the given labels
func (sr *ServiceRegistry) GetServicesByLabel(labels map[string]string) []*ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	var matchingServices []*ServiceInfo
	
	for _, service := range sr.services {
		if sr.labelsMatch(service.Labels, labels) {
			matchingServices = append(matchingServices, sr.copyService(service))
		}
	}
	
	return matchingServices
}

// GetServicesByAnnotation returns services matching the given annotations
func (sr *ServiceRegistry) GetServicesByAnnotation(annotations map[string]string) []*ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	var matchingServices []*ServiceInfo
	
	for _, service := range sr.services {
		if sr.labelsMatch(service.Annotations, annotations) {
			matchingServices = append(matchingServices, sr.copyService(service))
		}
	}
	
	return matchingServices
}

// GetHealthyEndpoints returns healthy endpoints for a service
func (sr *ServiceRegistry) GetHealthyEndpoints(namespace, name string) []ServiceEndpoint {
	service := sr.GetService(namespace, name)
	if service == nil || service.Health.Status != "healthy" {
		return []ServiceEndpoint{}
	}
	
	var healthyEndpoints []ServiceEndpoint
	for _, endpoint := range service.Endpoints {
		if endpoint.Ready {
			healthyEndpoints = append(healthyEndpoints, endpoint)
		}
	}
	
	return healthyEndpoints
}

// UpdateServiceHealth updates the health status of a service
func (sr *ServiceRegistry) UpdateServiceHealth(namespace, name string, health HealthStatus) bool {
	sr.mutex.Lock()
	defer sr.mutex.Unlock()
	
	key := sr.getServiceKey(namespace, name)
	if service, exists := sr.services[key]; exists {
		service.Health = health
		service.LastUpdated = time.Now()
		return true
	}
	return false
}

// UpdateServiceEndpoints updates the endpoints of a service
func (sr *ServiceRegistry) UpdateServiceEndpoints(namespace, name string, endpoints []ServiceEndpoint) bool {
	sr.mutex.Lock()
	defer sr.mutex.Unlock()
	
	key := sr.getServiceKey(namespace, name)
	if service, exists := sr.services[key]; exists {
		service.Endpoints = endpoints
		service.LastUpdated = time.Now()
		return true
	}
	return false
}

// CleanupStaleServices removes services that haven't been updated recently
func (sr *ServiceRegistry) CleanupStaleServices(maxAge time.Duration) int {
	sr.mutex.Lock()
	defer sr.mutex.Unlock()
	
	cutoff := time.Now().Add(-maxAge)
	removed := 0
	
	for key, service := range sr.services {
		if service.LastUpdated.Before(cutoff) {
			delete(sr.services, key)
			removed++
		}
	}
	
	if removed > 0 {
		sr.lastSync = time.Now()
	}
	
	return removed
}

// GetServiceDependencies returns services that depend on the given service
func (sr *ServiceRegistry) GetServiceDependencies(namespace, name string) []*ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	targetService := sr.getServiceKey(namespace, name)
	var dependents []*ServiceInfo
	
	for _, service := range sr.services {
		for _, dependency := range service.Metadata.Dependencies {
			if dependency == targetService || dependency == name {
				dependents = append(dependents, sr.copyService(service))
				break
			}
		}
	}
	
	return dependents
}

// GetServicesByLoadBalancingStrategy returns services using a specific load balancing strategy
func (sr *ServiceRegistry) GetServicesByLoadBalancingStrategy(strategy string) []*ServiceInfo {
	sr.mutex.RLock()
	defer sr.mutex.RUnlock()
	
	var services []*ServiceInfo
	for _, service := range sr.services {
		if service.Metadata.LoadBalancing.Strategy == strategy {
			services = append(services, sr.copyService(service))
		}
	}
	
	return services
}

// Helper methods

func (sr *ServiceRegistry) getServiceKey(namespace, name string) string {
	return namespace + "/" + name
}

func (sr *ServiceRegistry) copyService(service *ServiceInfo) *ServiceInfo {
	// Create a deep copy of the service to prevent external modifications
	copy := *service
	
	// Copy slices and maps
	copy.Ports = make([]ServicePort, len(service.Ports))
	copy.Endpoints = make([]ServiceEndpoint, len(service.Endpoints))
	copy.Labels = make(map[string]string)
	copy.Annotations = make(map[string]string)
	
	copy(copy.Ports, service.Ports)
	copy(copy.Endpoints, service.Endpoints)
	
	for k, v := range service.Labels {
		copy.Labels[k] = v
	}
	
	for k, v := range service.Annotations {
		copy.Annotations[k] = v
	}
	
	// Copy metadata
	copy.Metadata = service.Metadata
	copy.Metadata.Dependencies = make([]string, len(service.Metadata.Dependencies))
	copy(copy.Metadata.Dependencies, service.Metadata.Dependencies)
	
	copy.Metadata.LoadBalancing.Weights = make(map[string]int)
	for k, v := range service.Metadata.LoadBalancing.Weights {
		copy.Metadata.LoadBalancing.Weights[k] = v
	}
	
	copy.Metadata.LoadBalancing.Config = make(map[string]string)
	for k, v := range service.Metadata.LoadBalancing.Config {
		copy.Metadata.LoadBalancing.Config[k] = v
	}
	
	copy.Metadata.CustomMetadata = make(map[string]string)
	for k, v := range service.Metadata.CustomMetadata {
		copy.Metadata.CustomMetadata[k] = v
	}
	
	return &copy
}

func (sr *ServiceRegistry) labelsMatch(serviceLabels, queryLabels map[string]string) bool {
	for key, value := range queryLabels {
		if serviceValue, exists := serviceLabels[key]; !exists || serviceValue != value {
			return false
		}
	}
	return true
}
