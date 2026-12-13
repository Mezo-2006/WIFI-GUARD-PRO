

#### **Arab Academy for Science, Technology & Maritime Transport** 

##### **College of Engineering and Technology** 

##### **Branch :Computer Engineering** 

#### **Project** 

# **<mark>Idea 1: Simple Network Monitoring System</mark>** 

### **1. Project Overview** 

#### **Objective:** 

<mark>Develop a simple network monitoring system using Bash scripting on Linux. The system will check internet connectivity, display basic network information,</mark> monitor data usage, and generate simple network reports. 

<mark>The goal is to help users understand their network status and monitor their internet usage through a simple interactive interface.</mark> 

## **<mark>2. Project Specifications</mark>** 

#### **2.1. Main Features** 

#### **<mark>1. Internet Connection Check</mark>** 

- <mark>Check whether the internet connection is available.</mark> 

- <mark>Display the connection status (Connected or Disconnected).</mark> 

- <mark>Detect internet connection failures.</mark> 

#### **<mark>2. Network Information</mark>** 

- <mark>Display the device's IP address.</mark> 

- <mark>Show the network interface name.</mark> 

- <mark>Display the network interface status.</mark> 

#### **<mark>3. Network Usage Monitoring</mark>** 

- <mark>Display the amount of data sent and received.</mark> 

- <mark>Show basic network usage statistics.</mark> 

EDQMS  2/3 

Page **1** of **8** 

#### **<mark>4. Network Reporting</mark>** 

- <mark>Save network monitoring results in TXT files.</mark> 

- <mark>Record the date and time of each monitoring operation.</mark> 

- Generate simple network reports. 

#### **<mark>2.2. Technical Requirements</mark>** 

##### **<mark>Programming Language:</mark>** 

- <mark>Bash Scripting.</mark> 

##### **<mark>Operating System:</mark>** 

- <mark>Ubuntu Linux.</mark> 

#### **<mark>Tools and Technologies:</mark>** 

- <mark>Bash: Writing the main monitoring scripts.</mark> 

- <mark>Ping: Checking internet connectivity.</mark> 

- <mark>IP: Displaying network information.</mark> 

- <mark>vnStat (Optional): Monitoring data usage.</mark> 

- <mark>Dialog: Creating a simple interactive text-based interface.</mark> 

- TXT Files: Storing monitoring reports. 

### **3. Team Roles (5 Members)** 

##### **<mark>Member 1: Internet Connection Monitoring</mark>** 

- <mark>Develop Bash scripts to check internet connectivity.</mark> 

- <mark>Use Ping to test the connection.</mark> 

- <mark>Display connection status.</mark> 

##### **<mark>Member 2: Network Information Collection</mark>** 

- <mark>Display the device's IP address.</mark> 

- <mark>Identify network interfaces.</mark> 

- <mark>Check network interface status.</mark> 

##### **<mark>Member 3: Network Usage Monitoring</mark>** 

- <mark>Monitor uploaded and downloaded data.</mark> 

- <mark>Display basic network usage statistics.</mark> 

- <mark>Use vnStat if needed.</mark> 

EDQMS  2/3 

Page **2** of **8** 

##### **<mark>Member 4: Interface Development</mark>** 

- <mark>Create an interactive menu using Dialog.</mark> 

- <mark>Display network information.</mark> 

- <mark>Connect the interface with the monitoring scripts.</mark> 

##### **<mark>Member 5: Reporting and Documentation</mark>** 

- <mark>Save monitoring results in TXT files.</mark> 

- <mark>Generate simple network reports.</mark> 

- <mark>Test the complete system.</mark> 

- Prepare project documentation and installation instructions. 

### **4. Project Deliverables** 

- Bash Network Monitoring Scripts. 

- <mark>Internet Connectivity Checker.</mark> 

- <mark>Network Information Display.</mark> 

- <mark>Network Usage Monitoring.</mark> 

- <mark>Interactive Text-Based Interface.</mark> 

- <mark>Network Reports (TXT Files).</mark> 

- Installation and User Documentation. 

## **5. Project Stages** 

###### **<mark>Stage 1: Basic Network Monitoring</mark>** 

- <mark>Create the main Bash script.</mark> 

- <mark>Check internet connectivity.</mark> 

- <mark>Collect basic network information.</mark> 

- <mark>Display network interface status.</mark> 

###### **<mark>Stage 2: Network Usage Monitoring</mark>** 

- <mark>Monitor uploaded and downloaded data.</mark> 

- <mark>Display basic usage statistics.</mark> 

- <mark>Integrate vnStat if necessary.</mark> 

###### **<mark>Stage 3: Interface and Reporting</mark>** 

- <mark>Create an interactive menu using Dialog.</mark> 

- <mark>Connect all monitoring functions.</mark> 

- <mark>Save monitoring results in TXT files.</mark> 

- Test the complete system. 

EDQMS  2/3 

Page **3** of **8** 

#### **<mark>6. Recommended Tools</mark>** 

- Visual Studio Code. 

- <mark>Ubuntu Linux Virtual Machine.</mark> 

- <mark>GitHub or GitLab.</mark> 

- <mark>Bash Terminal.</mark> 

- <mark>Dialog.</mark> 

- <mark>Ping and IP Linux commands.</mark> 

- <mark>vnStat (Optional).</mark> 

## **<mark>7. Project Scope</mark>** 

This project focuses on basic network monitoring rather than advanced <mark>network analysis. It does not require Docker, Python, InfluxDB, or a webbased dashboard. The system will be developed using simple Bash scripts and basic Linux networking tools, making it easier to implement, test, and</mark> maintain. 



EDQMS  2/3 

Page **4** of **8** 

# **<mark>Idea 2: Simple Linux Backup and Recovery System</mark>** 

##### **1. Project Overview** 

##### **Objective:** 

<mark>Develop a simple backup and recovery system using Bash scripting on Linux. The system allows users to create backups of important files and directories,</mark> restore their files when needed, and view previously created backups. 

<mark>The main goal is to provide an easy way to protect important data and recover it in case of accidental deletion or data loss.</mark> 

##### **<mark>2. Project Specifications</mark>** 

##### **2.1. Main Features** 

##### **<mark>1. Backup Creation</mark>** 

- <mark>Allow users to select files or directories.</mark> 

- <mark>Create backup copies of selected files.</mark> 

- <mark>Compress backup files using Tar/Gzip.</mark> 

##### **<mark>2. File Restoration</mark>** 

- <mark>Display available backup files.</mark> 

- <mark>Allow users to select a backup.</mark> 

- <mark>Restore files from the selected backup.</mark> 

##### **<mark>3. Backup History</mark>** 

- <mark>Display previously created backups.</mark> 

- <mark>Show backup names and creation dates.</mark> 

- <mark>Store backup records in a simple text file.</mark> 

##### **<mark>4. Storage Information</mark>** 

- <mark>Display available disk space.</mark> 

- <mark>Show the size of backup files.</mark> 

- Display the total backup storage used. 

##### **<mark>2.2. Technical Requirements</mark>** 

EDQMS  2/3 

Page **5** of **8** 

##### **<mark>Programming Language:</mark>** 

- <mark>Bash Scripting.</mark> 

##### **<mark>Operating System:</mark>** 

- <mark>Ubuntu Linux.</mark> 

##### **<mark>Tools and Technologies:</mark>** 

- <mark>Bash: Writing the main backup and recovery scripts.</mark> 

- <mark>Tar/Gzip: Creating and compressing backups.</mark> 

- <mark>Dialog: Creating a simple interactive text-based interface.</mark> 

- <mark>Cron (Optional): Scheduling automatic backups.</mark> 

- <mark>TXT Files: Storing backup history and logs.</mark> 

- Linux Commands: cp, ls, df, and du. 

##### **3. Team Roles (5 Members)** 

##### **<mark>Member 1: Backup Creation</mark>** 

- <mark>Develop scripts to create backups.</mark> 

- <mark>Allow users to select files and directories.</mark> 

- <mark>Compress backup files using Tar/Gzip.</mark> 

##### **<mark>Member 2: File Restoration</mark>** 

- <mark>Display available backups.</mark> 

- <mark>Allow users to restore selected files.</mark> 

- <mark>Verify that restored files exist.</mark> 

##### **<mark>Member 3: Backup Management</mark>** 

- <mark>Manage backup files and directories.</mark> 

- <mark>Display available storage space.</mark> 

- <mark>Calculate backup file sizes.</mark> 

##### **<mark>Member 4: Interface Development</mark>** 

- <mark>Create an interactive menu using Dialog.</mark> 

- <mark>Connect the interface with backup and recovery scripts.</mark> 

- <mark>Display backup options and results.</mark> 

EDQMS  2/3 

Page **6** of **8** 

##### **<mark>Member 5: Reporting and Documentation</mark>** 

- <mark>Save backup history in TXT files.</mark> 

- <mark>Record backup dates and operation status.</mark> 

- <mark>Test the complete system.</mark> 

- Prepare installation instructions and user documentation. 

##### **4. Project Deliverables** 

- Bash Backup and Recovery Scripts. 

- <mark>File Compression System.</mark> 

- <mark>File Restoration System.</mark> 

- <mark>Backup History Tracking.</mark> 

- <mark>Interactive Text-Based Interface.</mark> 

- <mark>Backup Logs and Reports.</mark> 

- Installation and User Documentation. 

##### **5. Project Stages** 

##### **<mark>Stage 1: Backup Creation</mark>** 

- <mark>Create the main Bash script.</mark> 

- <mark>Allow users to select files and directories.</mark> 

- <mark>Create backup copies.</mark> 

- <mark>Compress backups using Tar/Gzip.</mark> 

##### **<mark>Stage 2: File Recovery and Management</mark>** 

- <mark>Display available backup files.</mark> 

- <mark>Implement file restoration.</mark> 

- <mark>Verify restored files.</mark> 

- <mark>Display backup storage information.</mark> 

##### **<mark>Stage 3: Interface and Reporting</mark>** 

- <mark>Create an interactive menu using Dialog.</mark> 

- <mark>Connect all system functions.</mark> 

- <mark>Save backup history and logs.</mark> 

- Test the complete system. 

EDQMS  2/3 

Page **7** of **8** 

##### **6. Recommended Tools** 

- Visual Studio Code. 

- <mark>Ubuntu Linux Virtual Machine.</mark> 

- <mark>GitHub or GitLab.</mark> 

- <mark>Bash Terminal.</mark> 

- <mark>Dialog.</mark> 

- <mark>Tar/Gzip.</mark> 

- Basic Linux Commands. 

##### **7. Project Scope** 

<mark>This project focuses on basic file backup and recovery operations. It does not require Docker, Python, databases, or advanced reporting systems. The system uses simple Bash scripts and built-in Linux tools to create, compress, manage, and restore backups. Automatic scheduling using Cron can be added as an</mark> optional feature if time permits. 

**No plagiarism is allowed.** All work must be original and not derived from other teams or previously submitted projects. 

**Project Deadline:** week 15 (if you didnot make discussion with TA project will be graded zero). 

EDQMS  2/3 

Page **8** of **8** 

